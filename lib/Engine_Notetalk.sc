// Engine_Notetalk
//
// Analysis and synthesis engine for the notetalk norns script.
//
// Analysis: reads the norns audio input (context.in_b), detects onsets
// (Onsets UGen on a 512-point FFT) and tracks pitch (Pitch UGen with
// clarity output). Results are sent to the Lua side as OSC messages on
// matron's port (10111):
//
//   /notetalk/onset  hz clarity amp    -- one message per detected onset
//   /notetalk/pitch  hz clarity amp    -- continuous stream, pitch_rate Hz
//
// Synthesis: a small polyphonic voice (two detuned saws crossfaded with a
// square, a sub sine and a 2-operator FM sine, through a Moog-style ladder
// filter with its own envelope), addressed by voice id from Lua
// (note_on id hz vel / note_off id). Voices play into a private bus; a
// single fx synth adds reverb and sends the result to the output.
//
// Mix: the analysis synth also passes the input to the output ("dry") and
// the fx synth scales the synth ("wet"). Lua sets both with mix.

Engine_Notetalk : CroneEngine {
  classvar <maxTails = 6;

  var analysis, fx, fxBus;
  var voiceGroup;
  var voices, tails;
  var onsetFunc, pitchFunc;
  var lua;

  // current voice settings, sent to every new voice
  var vp;
  var vSpread = 0.5;

  *new { arg context, doneCallback;
    ^super.new(context, doneCallback);
  }

  alloc {
    lua = NetAddr("127.0.0.1", 10111);
    voices = Dictionary.new;
    tails = List.new;
    vp = Dictionary[
      \amp -> 0.55, \cutoff -> 2400, \res -> 0.3, \fenv -> 1,
      \attack -> 0.005, \decay -> 0.3, \sustain -> 0.7, \release -> 0.4,
      \wave -> 0, \detune -> 8, \sub -> 0.3, \sine -> 0, \fm -> 0, \ratio -> 2
    ];

    fxBus = Bus.audio(context.server, 2);
    voiceGroup = Group.tail(context.xg);

    SynthDef(\notetalk_analysis, {
      arg in_b, out_b, gain = 1, threshold = 0.5, mingap = 10, pitch_rate = 50,
        min_hz = 60, max_hz = 1000, amp_floor = 0.01, dry = 0;
      var raw, sig, chain, onset, hz, clarity, amp;

      raw = In.ar(in_b, 2);
      sig = Mix.ar(raw) * 0.5 * gain;
      amp = Amplitude.kr(sig, 0.005, 0.12);

      chain = FFT(LocalBuf(512), sig);
      onset = Onsets.kr(chain, threshold, \rcomplex, mingap: mingap);
      // ignore onsets on near-silence
      onset = onset * (amp > amp_floor);

      # hz, clarity = Pitch.kr(sig,
        initFreq: 220, minFreq: min_hz, maxFreq: max_hz,
        execFreq: 100, median: 5, ampThreshold: amp_floor,
        peakThreshold: 0.5, clar: 1);

      SendReply.kr(onset, '/notetalk/onset', [hz, clarity, amp]);
      SendReply.kr(Impulse.kr(pitch_rate), '/notetalk/pitch', [hz, clarity, amp]);

      // dry: the input itself, at the mix level
      Out.ar(out_b, raw * Lag.kr(dry, 0.05));
    }).add;

    SynthDef(\notetalk_voice, {
      arg out, hz = 220, vel = 0.8, gate = 1, amp = 0.55, pan = 0,
        cutoff = 2400, res = 0.3, fenv = 1,
        attack = 0.005, decay = 0.3, sustain = 0.7, release = 0.4,
        wave = 0, detune = 8, sub = 0.3, sine = 0, fm = 0, ratio = 2;
      var env, fenvGen, d, analog, fmsine, snd, freq;

      env = EnvGen.kr(Env.adsr(attack, decay, sustain, release), gate, doneAction: Done.freeSelf);
      // filter / fm envelope: fast attack, decays with the amp envelope's decay
      fenvGen = EnvGen.kr(Env.perc(0.002, decay * 1.5 + 0.05));

      d = detune / 1200 * 0.6931; // cents -> approx ratio offset
      analog = ((Saw.ar(hz * (1 + d)) + Saw.ar(hz * (1 - d))) * 0.5 * (1 - wave))
        + (Pulse.ar(hz, 0.5) * wave);
      analog = analog + (SinOsc.ar(hz * 0.5) * sub);
      fmsine = SinOsc.ar(hz, SinOsc.ar(hz * ratio) * fm * (0.3 + (0.7 * fenvGen)));
      snd = (analog * (1 - sine)) + (fmsine * sine);

      freq = cutoff * (0.5 + vel) * (2 ** (fenv * fenvGen));
      // the ladder filter loses level as resonance rises; make some of it up
      snd = MoogFF.ar(snd, freq.clip(30, 16000), res * 3.6) * (1 + (res * 2));
      Out.ar(out, Pan2.ar(snd * env * amp * vel, pan));
    }).add;

    SynthDef(\notetalk_fx, {
      arg in, out, wet = 1, reverb = 0.15, room = 0.7, damp = 0.5;
      var sig = In.ar(in, 2);
      sig = FreeVerb2.ar(sig[0], sig[1], reverb, room, damp);
      Out.ar(out, sig * Lag.kr(wet, 0.05));
    }).add;

    context.server.sync;

    analysis = Synth.new(\notetalk_analysis, [
      \in_b, context.in_b[0].index, \out_b, context.out_b.index
    ], context.xg, \addToHead);
    fx = Synth.new(\notetalk_fx, [\in, fxBus.index, \out, context.out_b.index], context.xg, \addToTail);

    // forward analysis replies from scsynth to matron (Lua osc.event)
    onsetFunc = OSCFunc({ arg msg;
      lua.sendMsg('/notetalk/onset', msg[3], msg[4], msg[5]);
    }, '/notetalk/onset', context.server.addr);

    pitchFunc = OSCFunc({ arg msg;
      lua.sendMsg('/notetalk/pitch', msg[3], msg[4], msg[5]);
    }, '/notetalk/pitch', context.server.addr);

    // --- analysis commands ---
    this.addCommand(\gain, "f", { arg msg; analysis.set(\gain, msg[1]) });
    this.addCommand(\onset_threshold, "f", { arg msg; analysis.set(\threshold, msg[1]) });
    this.addCommand(\onset_mingap, "f", { arg msg; analysis.set(\mingap, msg[1]) });
    this.addCommand(\amp_floor, "f", { arg msg; analysis.set(\amp_floor, msg[1]) });
    this.addCommand(\pitch_rate, "f", { arg msg; analysis.set(\pitch_rate, msg[1]) });
    this.addCommand(\pitch_range, "ff", { arg msg;
      analysis.set(\min_hz, msg[1], \max_hz, msg[2]);
    });

    // --- mix commands ---
    this.addCommand(\dry, "f", { arg msg; analysis.set(\dry, msg[1]) });
    this.addCommand(\wet, "f", { arg msg; fx.set(\wet, msg[1]) });
    this.addCommand(\reverb, "f", { arg msg; fx.set(\reverb, msg[1]) });
    this.addCommand(\room, "f", { arg msg; fx.set(\room, msg[1]) });

    // --- voice commands ---
    this.addCommand(\note_on, "iff", { arg msg;
      var id = msg[1].asInteger, hz = msg[2], vel = msg[3];
      var pan = ((id - 1) % 8).linlin(0, 7, -1, 1) * vSpread;
      this.releaseVoice(id);
      voices[id] = Synth.new(\notetalk_voice,
        [\out, fxBus.index, \hz, hz, \vel, vel, \pan, pan] ++ vp.asKeyValuePairs,
        voiceGroup);
      NodeWatcher.register(voices[id], true); // so isPlaying works for tails
    });

    this.addCommand(\note_off, "i", { arg msg; this.releaseVoice(msg[1].asInteger) });

    this.addCommand(\all_off, "", {
      voiceGroup.set(\gate, -1.05); // fast 50 ms fade
      voices.clear;
      tails.clear;
    });

    this.addCommand(\spread, "f", { arg msg; vSpread = msg[1] });

    // every voice setting: stored for new voices and sent to sounding ones
    vp.keys.do { arg key;
      this.addCommand(key, "f", { arg msg;
        vp[key] = msg[1];
        voiceGroup.set(key, msg[1]);
      });
    };
  }

  // Release a voice and keep its tail. Long releases at high note rates
  // could pile up many synths on a Pi 3, so only maxTails tails may ring
  // at once; the oldest beyond that is faded out in 50 ms.
  releaseVoice { arg id;
    var v = voices[id], old;
    if (v.notNil) {
      voices.removeAt(id);
      v.set(\gate, 0);
      tails.removeAllSuchThat { arg t; t.isPlaying.not };
      tails.add(v);
      while { tails.size > maxTails } {
        old = tails.removeAt(0);
        if (old.isPlaying) { old.set(\gate, -1.05) };
      };
    };
  }

  free {
    onsetFunc.free;
    pitchFunc.free;
    analysis.free;
    fx.free;
    voiceGroup.free;
    fxBus.free;
  }
}
