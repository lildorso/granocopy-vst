import("stdfaust.lib");

delay_ms     = hslider("Delay [unit:ms][style:knob]", 350, 20, 600, 1) : si.smoo;
drive_db     = hslider("Drive [unit:dB][style:knob]", 0, 0, 24, 0.1) : si.smoo;
feedback     = hslider("Feedback [style:knob]", 0.45, 0, 1.18, 0.01) : si.smoo;
mix          = hslider("Mix [style:knob]", 0.4, 0, 1, 0.01) : si.smoo;
mod_depth    = hslider("Mod Depth [style:knob]", 0.25, 0, 1, 0.01) : si.smoo;
mod_rate     = hslider("Mod Rate [unit:Hz][style:knob]", 0.35, 0.05, 3, 0.01) : si.smoo;
runaway_ceil = hslider("Loop Ceiling [style:knob]", 0.85, 0.2, 1.5, 0.01) : si.smoo;

// Controlli stile Micro POG (solo sulle ripetizioni)
oct_up_lvl   = hslider("Octave Up [style:knob]", 0.85, 0, 1.5, 0.01) : si.smoo;
oct_down_lvl = hslider("Octave Down [style:knob]", 0.85, 0, 1.5, 0.01) : si.smoo;
oct_mix      = hslider("Octave Mix [style:knob]", 0.65, 0, 1, 0.01) : si.smoo;
panic_fb     = button("Kill Feedback");

lfo_samples  = os.osc(mod_rate) * (mod_depth * 35.0);
base_samples = delay_ms * 0.001 * ma.SR;
dt_samples   = max(16.0, base_samples + lfo_samples);

// Drive sull'ingresso con compensazione morbida del livello
drive_gain     = ba.db2linear(drive_db);
input_drive(x) = (x * drive_gain : ma.tanh) / max(0.5, min(2.5, sqrt(drive_gain)));

// Filtro BBD tipico del Carbon Copy
bbd_tone(x) = x : fi.lowpass(2, 2400) : fi.highpass(1, 90);

// Pitch shifter a rampa con compensazione del crossfade
pog_shift(ratio, win_ms, x) = ((d1 * w1 + d2 * w2) * 1.35)
with {
    win_samp = max(320.0, win_ms * 0.001 * ma.SR);
    rate     = (1.0 - ratio) / win_samp;
    phase1   = (+(rate) : ma.frac) ~ _;
    phase2   = (phase1 + 0.5) : ma.frac;

    w1 = sin(ma.PI * phase1);
    w2 = sin(ma.PI * phase2);

    d_min = 64.0;
    d1 = de.fdelay(65536, d_min + phase1 * win_samp, x);
    d2 = de.fdelay(65536, d_min + phase2 * win_samp, x);
};

// Voci di ottava più aperte e presenti sul wet
oct_up_voice(x)   = pog_shift(2.0, 36.0, x) : fi.lowpass(2, 6500) : fi.highpass(1, 220) : *(1.6);
oct_down_voice(x) = pog_shift(0.5, 70.0, x) : fi.lowpass(2, 1600) : fi.highpass(1, 40)  : *(1.7);

// Bilanciamento dedicato tra ripetizione base (x) e somma delle ottave
octaves_only(x) = (
    oct_up_voice(x)   * oct_up_lvl
    + oct_down_voice(x) * oct_down_lvl
) : ma.tanh;

pog_wet_voicing(x) = (
    x * (1.0 - oct_mix)
    + octaves_only(x) * oct_mix
) : ma.tanh;

// Loop Ceiling solo sul rientro di feedback
fb_limiter(x) = ma.tanh(x / max(0.05, runaway_ceil)) * runaway_ceil;

kill_env = panic_fb : si.smooth(ba.tau2pole(0.02));
fb_gain  = feedback * (1.0 - kill_env);

// Delay con feedback: il segnale wet passa dal voicing POG senza toccare il dry
carbon_wet(x) = (
    (x : bbd_tone) + _
) ~ (de.fdelay(65536, dt_samples) : fb_limiter : *(fb_gain)) : pog_wet_voicing;

carbon_mono(x) = driven * (1.0 - mix) + carbon_wet(driven) * mix
with {
    driven = input_drive(x);
};

process = _ <: carbon_mono, carbon_mono;