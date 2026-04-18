(
SynthDef(\warmpad, { |out=0, freq=440, amp=0.2, pan=0, gate=1, atk=2, rel=3,
    cutoffMul=4, cutoffLfoRate=0.015, cutoffLfoDepth=0.2, resLfoRate=0.01, resBase=0.3, resLfoDepth=0.2,
    foldDrive=1.5, foldAtk=2.5|
    var sig, env, cutoff, rq, foldEnv;
    env = EnvGen.kr(Env.asr(atk, 1, rel, \sin), gate, doneAction: 2);
    cutoff = freq * cutoffMul * (1 + (SinOsc.kr(cutoffLfoRate) * cutoffLfoDepth));
    rq = resBase + (SinOsc.kr(resLfoRate, pi/2) * resLfoDepth);
    sig = LFTri.ar(freq) + LFTri.ar(freq * 1.005) + SinOsc.ar(freq * 0.998, 0, 0.3);
    foldEnv = EnvGen.kr(Env([0.8, foldDrive], [foldAtk], \sin), gate);
    sig = Fold.ar(sig * foldEnv, -1, 1);
    sig = RLPF.ar(sig, cutoff.clip(20, 18000), rq.clip(0.05, 1));
    sig = sig + CombL.ar(sig, 0.2, 0.15, 1.5, 0.2);
    Out.ar(out, Pan2.ar(sig * env * amp, pan));
}).add;

SynthDef(\pluck, { |out=0, freq=440, amp=0.15, pan=0, gate=1, decay=3,
    struct=0.3, pos=0.25, bright=0.6, posLfoRate=0.2, posLfoDepth=0.1,
    vibRate=5, vibCents=2.5, vibDelay=0.2|
    var sig, env, exc, ratios, amps, decays, harm, inharm, nModes=5, posMod,
        vibDepth, vibEnv, vibrato, freqMod;
    env = EnvGen.kr(Env.asr(0.001, 1, decay, \sin), gate, doneAction: 2);
    exc = PinkNoise.ar(0.5) * EnvGen.ar(Env.perc(0.001, 0.01));
    harm = [1, 2, 3, 4, 5];
    inharm = [1, 2.76, 5.4, 8.93, 13.34];
    ratios = harm.collect({ |h, i| (h * (1 - struct)) + (inharm[i] * struct) });
    posMod = (pos + (SinOsc.kr(posLfoRate) * posLfoDepth)).clip(0.05, 0.95);
    amps = Array.fill(nModes, { |i| (posMod * pi * (i + 1)).sin.abs });
    amps = amps / (amps.sum + 0.001);
    decays = Array.fill(nModes, { |i| decay * (bright + ((1 - bright) * ((nModes - i) / nModes))) });
    vibDepth = (2 ** (vibCents / 1200)) - 1;
    vibEnv = EnvGen.kr(Env([0, 0, 1], [vibDelay, 0.15], \sin));
    vibrato = 1 + (SinOsc.kr(vibRate) * vibDepth * vibEnv);
    freqMod = freq * vibrato;
    sig = DynKlank.ar(`[ratios, amps, decays], exc, freqscale: freqMod);
    sig = HPF.ar(sig, 80);
    Out.ar(out, Pan2.ar(sig * env * amp, pan));
}).add;

SynthDef(\fxbus, { |in=0, out=0, amp=1, mix=0.3,
    roomsize=80, revtime=3.5, damp=0.3, spread=20,
    shimmer=0.25, shimmerWin=0.2,
    thresh=0.5, slopeAbove=0.6, makeup=1.2|
    var dry, wet, sig, shimmerFb, verbIn, shifted;
    dry = In.ar(in, 2);
    shimmerFb = LocalIn.ar(2);
    verbIn = (dry.sum * 0.5) + (shimmerFb.sum * 0.5 * shimmer);
    wet = GVerb.ar(verbIn, roomsize, revtime, damp, 0.5, spread, 0, 0.7, 0.5, 300);
    shifted = PitchShift.ar(wet, shimmerWin, 2, 0, 0.004);
    LocalOut.ar(LeakDC.ar(HPF.ar(shifted, 200)));
    sig = (dry * (1 - mix)) + (wet * mix);
    sig = Compander.ar(sig, sig, thresh, 1, slopeAbove, 0.01, 0.1) * makeup;
    Out.ar(out, sig * amp);
}).add;
)

(
~clock = TempoClock(120/60).permanent_(true);
~barLength = 4;

if(~fx.notNil) { ~fx.free };
~fxBus = Bus.audio(s, 2);
~fx = Synth.tail(nil, \fxbus, [\in, ~fxBus]);

~textToNotes = { |text|
    text.as(Array).collect({ |ch| 36 + (ch.ascii % 24) });
};

~textToDurs = { |text, bar|
    var raw = text.as(Array).collect({ |ch| (ch.ascii % 8) + 1 });
    var total = raw.sum;
    raw * (bar / total);
};

~textToDecays = { |text|
    text.as(Array).collect({ |ch| (ch.ascii % 6) + 1 });
};

~textToPluckParams = { |text|
    text.as(Array).collect({ |ch|
        var a = ch.ascii;
        (
            struct: (a % 10) / 10,
            pos: ((a % 6) + 1) / 10,
            bright: ((a % 7) + 3) / 10,
            posLfoRate: ((a % 4) + 1) / 10,
            posLfoDepth: ((a % 4) + 1) / 20
        )
    });
};

~textToBars = { |text|
    var len = text.size;
    var notesPerBar = 16;
    var barsNeeded = (len / notesPerBar).ceil;
    [1, 4, 8, 16, 32, 64, 128, 256, 512, 1024].detect({ |b| b >= barsNeeded }) ? 1024;
};

~textToFilterParams = { |text, chordSize|
    var chars = text.as(Array);
    chars.clump(chordSize).collect({ |grp|
        var avg = grp.collect(_.ascii).mean;
        (
            cutoffMul: (avg % 6) + 2,
            cutoffLfoDepth: (avg % 5) / 10,
            resBase: (avg % 4 + 1) / 10,
            resLfoDepth: (avg % 3) / 10,
            foldDrive: ((avg % 6) / 5) + 1.1
        )
    });
};

~scale = Scale.dorian;  // set to nil to disable scale quantization
~root = 0;

~snapToScale = { |note|
    if(~scale.notNil) {
        var oct = (note / 12).floor;
        var pc = note % 12;
        var degrees = ~scale.degrees;
        var nearest = degrees.minItem({ |d| (d - pc).abs });
        (oct * 12) + nearest + ~root;
    } { note };
};

~chordSize = 3;

~phrase = "knell";
~phraseBars = ~textToBars.(~phrase);
~notes = ~textToNotes.(~phrase);
~durs = ~textToDurs.(~phrase, ~barLength * ~phraseBars);
~notes.postln;
~durs.postln;

~filterParams = ~textToFilterParams.(~phrase, ~chordSize);

Pdefn(\padNotes, Pseq(~notes.collect(~snapToScale).clump(~chordSize), inf));
Pdefn(\padDurs, Pseq(~durs.clump(~chordSize).collect(_.sum), inf));
Pdefn(\padCutoffMul, Pseq(~filterParams.collect(_[\cutoffMul]), inf));
Pdefn(\padCutoffDepth, Pseq(~filterParams.collect(_[\cutoffLfoDepth]), inf));
Pdefn(\padResBase, Pseq(~filterParams.collect(_[\resBase]), inf));
Pdefn(\padResDepth, Pseq(~filterParams.collect(_[\resLfoDepth]), inf));
Pdefn(\padFoldDrive, Pseq(~filterParams.collect(_[\foldDrive]), inf));
Pdefn(\counterNotes, Pseq(~notes.reverse.collect({ |n| 60 + (72 - n) }).collect(~snapToScale), inf));
Pdefn(\counterDurs, Pseq(~textToDurs.(~phrase.reverse, ~barLength * ~phraseBars), inf));
Pdefn(\counterDecays, Pseq(~textToDecays.(~phrase.reverse), inf));

~pluckParams = ~textToPluckParams.(~phrase.reverse);
Pdefn(\counterStruct, Pseq(~pluckParams.collect(_[\struct]), inf));
Pdefn(\counterPos, Pseq(~pluckParams.collect(_[\pos]), inf));
Pdefn(\counterBright, Pseq(~pluckParams.collect(_[\bright]), inf));
Pdefn(\counterPosLfoRate, Pseq(~pluckParams.collect(_[\posLfoRate]), inf));
Pdefn(\counterPosLfoDepth, Pseq(~pluckParams.collect(_[\posLfoDepth]), inf));

Pdef(\seq, Pbind(
    \instrument, \warmpad,
    \out, ~fxBus,
    \midinote, Pdefn(\padNotes),
    \dur, Pdefn(\padDurs),
	\legato, 1.5,
	\atk, 2,
	\rel, 3,
    \cutoffMul, Pdefn(\padCutoffMul),
    \cutoffLfoDepth, Pdefn(\padCutoffDepth),
    \resBase, Pdefn(\padResBase),
    \resLfoDepth, Pdefn(\padResDepth),
    \foldDrive, Pdefn(\padFoldDrive),
    \pan, Prand([-0.5, 0.5], inf),
    \amp, 0.05
));

Pdef(\counterSeq, Pbind(
    \instrument, \pluck,
    \out, ~fxBus,
    \midinote, Pdefn(\counterNotes),
    \dur, Pdefn(\counterDurs),
    \legato, 1,
	\decay, Pdefn(\counterDecays),
    \struct, Pdefn(\counterStruct),
    \pos, Pdefn(\counterPos),
    \bright, Pdefn(\counterBright),
    \posLfoRate, Pdefn(\counterPosLfoRate),
    \posLfoDepth, Pdefn(\counterPosLfoDepth),
    \pan, Prand([0.5, -0.5], inf),
    \amp, 0.15
));

~setPhrase = { |text|
    Task({
        ~clock.timeToNextBeat(~barLength).wait;
        ~phrase = text;
        ~phraseBars = ~textToBars.(text);
        ~notes = ~textToNotes.(text);
        ~durs = ~textToDurs.(text, ~barLength * ~phraseBars);
        ~filterParams = ~textToFilterParams.(text, ~chordSize);
        Pdefn(\padNotes, Pseq(~notes.collect(~snapToScale).clump(~chordSize), inf));
        Pdefn(\padDurs, Pseq(~durs.clump(~chordSize).collect(_.sum), inf));
        Pdefn(\padCutoffMul, Pseq(~filterParams.collect(_[\cutoffMul]), inf));
        Pdefn(\padCutoffDepth, Pseq(~filterParams.collect(_[\cutoffLfoDepth]), inf));
        Pdefn(\padResBase, Pseq(~filterParams.collect(_[\resBase]), inf));
        Pdefn(\padResDepth, Pseq(~filterParams.collect(_[\resLfoDepth]), inf));
        Pdefn(\padFoldDrive, Pseq(~filterParams.collect(_[\foldDrive]), inf));
        Pdefn(\counterNotes, Pseq(~notes.reverse.collect({ |n| 60 + (72 - n) }).collect(~snapToScale), inf));
        Pdefn(\counterDurs, Pseq(~textToDurs.(text.reverse, ~barLength * ~phraseBars), inf));
        Pdefn(\counterDecays, Pseq(~textToDecays.(text.reverse), inf));
        ~pluckParams = ~textToPluckParams.(text.reverse);
        Pdefn(\counterStruct, Pseq(~pluckParams.collect(_[\struct]), inf));
        Pdefn(\counterPos, Pseq(~pluckParams.collect(_[\pos]), inf));
        Pdefn(\counterBright, Pseq(~pluckParams.collect(_[\bright]), inf));
        Pdefn(\counterPosLfoRate, Pseq(~pluckParams.collect(_[\posLfoRate]), inf));
        Pdefn(\counterPosLfoDepth, Pseq(~pluckParams.collect(_[\posLfoDepth]), inf));
    }.inEnvir).play(~clock);
};
)

Pdef(\seq).play(~clock, quant: ~barLength);
Pdef(\counterSeq).play(~clock, quant: ~barLength);

~setPhrase.("thanks, everyone!");

~clock.tempo = 1;

Pdef(\seq).stop; Pdef(\counterSeq).stop;
