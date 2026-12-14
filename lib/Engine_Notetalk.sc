// Engine_Notetalk
//
// Analysis and synthesis engine for the notetalk norns script.
//
// Source: the norns audio input (context.in_b), a looping sample file, or
// both. The sample is read into a mono buffer and played with PlayBuf.
//
// Analysis: detects onsets (Onsets UGen on a 512-point FFT), tracks pitch
// (Pitch UGen with clarity output) and measures the spectral centroid and
// flatness of the same FFT. Results are sent to the Lua side as OSC
// messages on matron's port (10111):
//
//   /notetalk/onset  hz clarity amp centroid flatness
//   /notetalk/pitch  hz clarity amp centroid flatness   (pitch_rate Hz)
//
// Expression: loudness and brightness ("vowel": a dark "oo" has a low
// centroid, a bright "ee" a high one) are mapped to a filter offset in
// octaves and written to a control bus that every synth voice reads, so
// the filter follows the voice with no traffic through Lua.
//
// Synthesis: a small polyphonic voice (two detuned saws crossfaded with a
// square, a sub sine and a 2-operator FM sine, through a Moog-style ladder
// filter with its own envelope), addressed by voice id from Lua
// (note_on id hz vel bendable / note_off id). Bendable voices follow the
// pitch bend bus (semitones). A tiny drum synth plays kick, snare and hat
// for consonants. Voices and drums play into a private bus; a single fx
// synth adds reverb and sends the result to the output.
//
// Mix: the analysis synth also passes the source to the output ("dry")
// and the fx synth scales the synth ("wet"). Lua sets both with mix.

Engine_Notetalk : CroneEngine {
  classvar <maxTails = 6;

  var analysis, fx, fxBus, bendBus, modBus;
  var voiceGroup;
  var voices, tails;
  var fileBuf;
  var onsetFunc, pitchFunc;
  var lua;

  // current voice settings, sent to every new voice
  var vp;
  var vSpread = 0.5;

  *new { arg context, doneCallback;
    ^super.new(context, doneCallback);
  }

  alloc {
    var s = context.server;
    lua = NetAddr("127.0.0.1", 10111);
    voices = Dictionary.new;
    tails = List.new;
    vp = Dictionary[
      \amp -> 0.55, \cutoff -> 2400, \res -> 0.3, \fenv -> 1,
      \attack -> 0.005, \decay -> 0.3, \sustain -> 0.7, \release -> 0.4,
      \wave -> 0, \detune -> 8, \sub -> 0.3, \sine -> 0, \fm -> 0, \ratio -> 2,
      \glide -> 0.03
    ];

    fxBus = Bus.audio(s, 2);
    bendBus = Bus.control(s, 1);
    modBus = Bus.control(s, 1);
    fileBuf = Buffer.alloc(s, 48000, 1); // silent until a file is loaded
    voiceGroup = Group.tail(context.xg);

    SynthDef(\notetalk_analysis, {
      arg in_b, out_b, mod_b, buf, gain = 1, threshold = 0.5, mingap = 10, pitch_rate = 50,
        min_hz = 60, max_hz = 1000, amp_floor = 0.01, dry = 0,
        in_level = 1, file_level = 0, file_rate = 1, t_restart = 0,
        loud_amt = 0, bright_amt = 0;
      var raw, inMono, file, sig, chain, onset, hz, clarity, amp,
        centroid, flatness, loud, bright, data;

      raw = In.ar(in_b, 2) * in_level;
      inMono = Mix.ar(raw) * 0.5;
      file = PlayBuf.ar(1, buf, BufRateScale.kr(buf) * file_rate, t_restart, loop: 1) * file_level;
      sig = (inMono + file) * gain;
      amp = Amplitude.kr(sig, 0.005, 0.12);

      chain = FFT(LocalBuf(512), sig);
      onset = Onsets.kr(chain, threshold, \rcomplex, mingap: mingap);
      // ignore onsets on near-silence
      onset = onset * (amp > amp_floor);
      centroid = Lag.kr(SpecCentroid.kr(chain), 0.03);
      flatness = Lag.kr(SpecFlatness.kr(chain), 0.03);

      # hz, clarity = Pitch.kr(sig,
        initFreq: 220, minFreq: min_hz, maxFreq: max_hz,
        execFreq: 100, median: 5, ampThreshold: amp_floor,
        peakThreshold: 0.5, clar: 1);

      data = [hz, clarity, amp, centroid, flatness];
      SendReply.kr(onset, '/notetalk/onset', data);
      SendReply.kr(Impulse.kr(pitch_rate), '/notetalk/pitch', data);

      // expression -> filter offset in octaves. Both measures are 0..1:
      // loudness from -50..-10 dB, brightness from 300..4000 Hz centroid
      // (only while there is sound, so silence does not close the filter).
      loud = amp.ampdb.linlin(-50, -10, 0, 1);
      bright = Lag.kr(Select.kr(amp > amp_floor, [0.5, centroid.explin(300, 4000, 0, 1)]), 0.08);
      Out.kr(mod_b, (loud_amt * (loud - 0.5) * 2) + (bright_amt * (bright - 0.5) * 2));

      // dry: the source itself, at the mix level
      Out.ar(out_b, (raw + (file ! 2)) * Lag.kr(dry, 0.05));
    }).add;

    SynthDef(\notetalk_voice, {
      arg out, bend_b, mod_b, hz = 220, vel = 0.8, gate = 1, amp = 0.55, pan = 0,
        cutoff = 2400, res = 0.3, fenv = 1,
        attack = 0.005, decay = 0.3, sustain = 0.7, release = 0.4,
        wave = 0, detune = 8, sub = 0.3, sine = 0, fm = 0, ratio = 2,
        bendable = 0, glide = 0.03;
      var env, fenvGen, d, analog, fmsine, snd, freq, f;

      env = EnvGen.kr(Env.adsr(attack, decay, sustain, release), gate, doneAction: Done.freeSelf);
      // filter / fm envelope: fast attack, decays with the amp envelope's decay
      fenvGen = EnvGen.kr(Env.perc(0.002, decay * 1.5 + 0.05));

      // pitch bend (semitones) only on bendable voices
      f = hz * (2 ** (Lag.kr(In.kr(bend_b) * bendable, glide) / 12));

      d = detune / 1200 * 0.6931; // cents -> approx ratio offset
      analog = ((Saw.ar(f * (1 + d)) + Saw.ar(f * (1 - d))) * 0.5 * (1 - wave))
        + (Pulse.ar(f, 0.5) * wave);
      analog = analog + (SinOsc.ar(f * 0.5) * sub);
      fmsine = SinOsc.ar(f, SinOsc.ar(f * ratio) * fm * (0.3 + (0.7 * fenvGen)));
      snd = (analog * (1 - sine)) + (fmsine * sine);

      freq = cutoff * (0.5 + vel) * (2 ** ((fenv * fenvGen) + In.kr(mod_b)));
      // the ladder filter loses level as resonance rises; make some of it up
      snd = MoogFF.ar(snd, freq.clip(30, 16000), res * 3.6) * (1 + (res * 2));
      Out.ar(out, Pan2.ar(snd * env * amp * vel, pan));
    }).add;

    // 0 = kick, 1 = snare, 2 = hat. Short and cheap.
    SynthDef(\notetalk_drum, {
      arg out, kind = 0, vel = 0.8, amp = 0.6;
      var env, snd, kick, snare, hat;
      env = EnvGen.kr(Env.perc(0.001, Select.kr(kind, [0.35, 0.18, 0.06])), doneAction: Done.freeSelf);
      kick = SinOsc.ar(EnvGen.kr(Env([160, 50], [0.08], \exp))) * 1.2;
      snare = (BPF.ar(WhiteNoise.ar, 1800, 0.8) * 1.5) + (SinOsc.ar(190) * 0.4);
      hat = HPF.ar(WhiteNoise.ar, 7000) * 0.6;
      snd = Select.ar(kind, [kick, snare, hat]);
      Out.ar(out, (snd * env * vel * amp) ! 2);
    }).add;

    SynthDef(\notetalk_fx, {
      arg in, out, wet = 1, reverb = 0.15, room = 0.7, damp = 0.5;
      var sig = In.ar(in, 2);
      sig = FreeVerb2.ar(sig[0], sig[1], reverb, room, damp);
      Out.ar(out, sig * Lag.kr(wet, 0.05));
    }).add;

    s.sync;

    analysis = Synth.new(\notetalk_analysis, [
      \in_b, context.in_b[0].index, \out_b, context.out_b.index,
      \mod_b, modBus.index, \buf, fileBuf.bufnum
    ], context.xg, \addToHead);
    fx = Synth.new(\notetalk_fx, [\in, fxBus.index, \out, context.out_b.index], context.xg, \addToTail);

    // forward analysis replies from scsynth to matron (Lua osc.event)
    onsetFunc = OSCFunc({ arg msg;
      lua.sendMsg('/notetalk/onset', msg[3], msg[4], msg[5], msg[6], msg[7]);
    }, '/notetalk/onset', s.addr);

    pitchFunc = OSCFunc({ arg msg;
      lua.sendMsg('/notetalk/pitch', msg[3], msg[4], msg[5], msg[6], msg[7]);
    }, '/notetalk/pitch', s.addr);

    // --- analysis commands ---
    this.addCommand(\gain, "f", { arg msg; analysis.set(\gain, msg[1]) });
    this.addCommand(\onset_threshold, "f", { arg msg; analysis.set(\threshold, msg[1]) });
    this.addCommand(\onset_mingap, "f", { arg msg; analysis.set(\mingap, msg[1]) });
    this.addCommand(\amp_floor, "f", { arg msg; analysis.set(\amp_floor, msg[1]) });
    this.addCommand(\pitch_rate, "f", { arg msg; analysis.set(\pitch_rate, msg[1]) });
    this.addCommand(\pitch_range, "ff", { arg msg;
      analysis.set(\min_hz, msg[1], \max_hz, msg[2]);
    });

    // --- source commands ---
    this.addCommand(\in_level, "f", { arg msg; analysis.set(\in_level, msg[1]) });
    this.addCommand(\file_level, "f", { arg msg; analysis.set(\file_level, msg[1]) });
    this.addCommand(\file_rate, "f", { arg msg; analysis.set(\file_rate, msg[1]) });
    this.addCommand(\file_restart, "", { analysis.set(\t_restart, 1) });
    this.addCommand(\file_load, "s", { arg msg;
      var path = msg[1].asString;
      if (File.exists(path)) {
        Buffer.readChannel(s, path, channels: [0], action: { arg b;
          var old = fileBuf;
          fileBuf = b;
          analysis.set(\buf, b.bufnum, \t_restart, 1);
          old.free;
        });
      } {
        ("notetalk: sample not found: " ++ path).postln;
      };
    });

    // --- expression commands ---
    this.addCommand(\loud_amt, "f", { arg msg; analysis.set(\loud_amt, msg[1]) });
    this.addCommand(\bright_amt, "f", { arg msg; analysis.set(\bright_amt, msg[1]) });
    this.addCommand(\bend, "f", { arg msg; bendBus.set(msg[1]) });

    // --- mix commands ---
    this.addCommand(\dry, "f", { arg msg; analysis.set(\dry, msg[1]) });
    this.addCommand(\wet, "f", { arg msg; fx.set(\wet, msg[1]) });
    this.addCommand(\reverb, "f", { arg msg; fx.set(\reverb, msg[1]) });
    this.addCommand(\room, "f", { arg msg; fx.set(\room, msg[1]) });

    // --- voice commands ---
    this.addCommand(\note_on, "iffi", { arg msg;
      var id = msg[1].asInteger, hz = msg[2], vel = msg[3], bendable = msg[4];
      var pan = ((id - 1) % 8).linlin(0, 7, -1, 1) * vSpread;
      this.releaseVoice(id);
      voices[id] = Synth.new(\notetalk_voice,
        [\out, fxBus.index, \bend_b, bendBus.index, \mod_b, modBus.index,
          \hz, hz, \vel, vel, \pan, pan, \bendable, bendable] ++ vp.asKeyValuePairs,
        voiceGroup);
      NodeWatcher.register(voices[id], true); // so isPlaying works for tails
    });

    this.addCommand(\note_off, "i", { arg msg; this.releaseVoice(msg[1].asInteger) });

    this.addCommand(\drum, "if", { arg msg;
      Synth.new(\notetalk_drum, [\out, fxBus.index, \kind, msg[1], \vel, msg[2]], voiceGroup);
    });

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
    bendBus.free;
    modBus.free;
    fileBuf.free;
  }
}
