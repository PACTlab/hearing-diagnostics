function params = sfoae_default_params()
% SFOAE_DEFAULT_PARAMS  Default parameters for swept SFOAE collection.
% Edit values here to change lab defaults.
% Do not add/remove fields without updating sfoae_make_stimulus,
% sfoae_validate_params, sfoae_online_analysis and sfoae_run.
%
% Paradigm (from SFOAEswept_CALIB/Run_SFswept_Auto_v02): a swept probe on
% driver 1 and a suppressor supp_offset_hz below it on driver 2, both in
% the same ear. Each trial is three intervals - probe alone, suppressor
% alone, both - and the SFOAE is the residual probe + supp - both. The
% suppressor polarity alternates from trial to trial.

params.measure_type       = 'SFOAE';

% Ear
params.ear = 'right';

% Stimulus type (swept only; the legacy README retires discrete SFOAEs)
params.stim_type          = 'swept';

% Calibration
params.cal_type     = 'FPL';
params.apply_ear_cal = true;
params.ear_cal_file = '';
params.sweep_cal    = 'filter';   % 'filter' | 'amplitude', as for DPOAE

% Sweep (the probe frequency)
params.min_f_hz       = 500;
params.max_f_hz       = 16000;
params.scale          = 'log';
params.speed          = -1;      % oct/s if log, Hz/s if linear; SIGN sets direction
params.sweepDirection = -1;      % -1 down (legacy default), +1 up
params.buffdur_ms     = 250;
params.rise_fall_ms   = 5;

% Suppressor
params.supp_offset_hz = 50;      % f_supp = f_probe - supp_offset_hz

% Levels, dB re 20 uPa RMS (FPL or SPL)
% Legacy attenuations worked out to roughly a 40 dB probe and a 60 dB
% suppressor. Confirm before collecting real data.
params.level_probe_dB = 40;
params.level_supp_dB  = 60;

% Presentation: trials (each = 3 intervals) when auto_stop is off.
params.trials        = 12;
params.isi_s         = 0.1;      % pause between intervals on hardware (legacy WaitSecs(0.1))

% Auto-stop
params.auto_stop     = false;
params.SNRcriterion  = 6;
params.maxTrials     = 50;
params.minTrials     = 12;

% Online analysis (Analyze_SFswept uses 40 ms / 512 points; the legacy
% live display used 60 ms / 128)
params.windowDuration_ms = 40;
params.npoints           = 512;
% Noise frequencies on the side the sweep has already passed
params.noisefreqs_multiplier = 1 - params.sweepDirection .* (0.10:0.02:0.16);

% Acquisition
params.fs = 48828.125;

% Recording: same mic chain as DPOAE (config mic_volts_to_pa)
params.mic_gain_dial = 10;
params.VtoSPL = mic_volts_to_pa(1, config_load(), params.mic_gain_dial) / 20e-6;

% Display
params.amplitude_window_dB = [-40 80];

% testing mode
params.stub_mode = false;
end
