function params = memr_default_params()
% MEMR_DEFAULT_PARAMS  Returns default parameters for MEMR data collection.
% Edit values here to change lab defaults.
% Do not add/remove fields without updating memr_make_stimulus,
% memr_validate_params, memr_stim_geometry and memr_run.

params.measure_type       = 'MEMR';

% Ear the probe is in. The click plays on driver 1 (RZ6 output A) and the
% elicitor on driver 2 (output B), both into this ear, so the ear picks
% which ear cal is used, never which driver plays.
params.ear = 'right';

% Stimulus type
params.stim_type          = 'swept';   % 'swept' or 'discrete' (discrete not built yet)

% -------------------------------------------------------------------
% Levels. The click and the elicitor each have their own calibration
% type, with the same names cal_apply_stimulus uses:
%   'atten'  the level IS the analog attenuation in dB, 0 = loudest.
%            No ear cal needed. Click default 20 dB, as in the probe cal.
%   'FPL'    the level is dB re 20 uPa forward pressure level, from the
%            ear cal.
%   'SPL'    the level is dB re 20 uPa SPL at the probe mic, from the ear cal.
% -------------------------------------------------------------------
params.click_cal_type     = 'atten';
params.click_level        = 20;        % dB attenuation when 'atten'; dB peFPL/peSPL otherwise
                                       % (original swept MEMR: 32 + 6 = 38 for the HB7)

params.elic_cal_type      = 'FPL';
params.elic_level_top     = 95;        % level at the TOP of the sweep. 'atten': attenuation (dB) at the top.
                                       % (original swept MEMR: 4 + 6 = 10 dB attenuation, which it
                                       % reported as a top level of about 89.5 dB)
params.level_range_db     = 54;        % the sweep runs from (top - range) up to top and back down

% Spectral correction of the stimuli with the ear cal's filter (both the
% click and the elicitor), on top of the level calibration above.
params.apply_ear_cal      = false;
params.ear_cal_file       = '';        % '' = newest ear cal in the session

% Elicitor noise
params.elic_bandwidth_hz  = 8000;      % Hz, two-sided
params.elic_fc            = 4500;      % Hz, center. 4500 Hz with BW = 8 kHz covers 0.5-8.5 kHz
params.elic_duration_ms   = 120;       % burst length (used by swept AND discrete)
params.pad_samps          = 256;       % silence between the end of a burst and the next click window

% Click
params.click_samps        = 5;         % samples in the click
params.click_win_dur_ms   = 41.92;     % ms; length of the window the click is recorded in

% Stimulus parameters for discrete
params.rise_fall_ms       = 5;

% Stimulus parameters for the swept elicitor
params.total_duration_s   = 4;         % approx. seconds for ONE half (up); the whole sweep is up + down
params.n_baseline_clicks  = 5;         % clicks at the start with no elicitor

% Presentation
params.trials             = 12;        % fixed trial count (the original used 20)
params.ThrowAway          = 1;         % trials played first and discarded, as in the original

% Auto Collect parameters: NOT USED. Kept for when a stopping rule is added.
% If one is added, restore these and update memr_validate_params and memr_run.
% params.auto_stop    = false;
% params.SNRcriterion = 6;
% params.maxTrials    = 50;
% params.minTrials    = 12;
% params.npoints      = 512;

% Acquisition
params.fs                 = 48828.125;     % TDT standard. Same literal as dpoae_default_params.

% Recording and analysis
% Probe mic amplifier dial (x1, x10, ...). The fixed 10x stage, the bare mic
% sensitivity and the volts-to-pascals conversion live in the config
% (mic_volts_to_pa), so MEMR, DPOAE, the probe cal and the ear cal agree.
params.mic_gain_dial = 10;

% Fitted amplitude in volts at the RZ6 input -> re 20 uPa
params.VtoSPL = mic_volts_to_pa(1, config_load(), params.mic_gain_dial) / 20e-6;

% Artifact rejection — placeholder
params.artifact_reject    = false;
params.artifact_thresh    = 40;        % ignored if artifact_reject is false

% Display
params.amplitude_window_dB  = [-2 2];
params.frequency_window_hz  = [100 10000];

% testing mode
params.stub_mode = false;   % set to true for testing without hardware
