function params = dpoae_default_params()
% DPOAE_DEFAULT_PARAMS  Returns default parameters for DPOAE data collection.
% Edit values here to change lab defaults.
% Do not add/remove fields without updating dpoae_make_stimulus,
% dpoae_validate_params and dpoae_run.

params.measure_type       = 'DPOAE';

% Ear 
params.ear = 'right'; 

% Stimulus type
params.stim_type          = 'swept';   % 'swept' or 'discrete'

% Calibration Type (stimulus) 
params.cal_type = 'FPL'; 
params.apply_ear_cal = true; 
params.ear_cal_file = ''; 

% How a sweep is made constant-level (FPL/SPL at every instant):
%   'filter'     the ear cal's correction filter is applied to the sweep
%   'amplitude'  the digital amplitude is shaped over time from the ear
%                cal's level curve (exact on the curve, no gain limits,
%                leaves the sweep's phase alone)
% Either way the run file records how flat the level came out.
params.sweep_cal = 'filter';

% Stimulus for both 
params.rise_fall_ms       = 5;
params.ratio = 1.22; 

% Stimulus parameters for discrete
params.duration_ms        = 500;
params.window_type         = 'hann'; 
params.f2_hz = [500, 1000, 2000, 4000, 8000]; % a vector of frquencies. 

% Stimulus parameters for swept tone
params.max_f2_hz = 16000; 
params.min_f2_hz = 500; 
params.scale = 'log'; 
params.speed = 1; % octaves if scale is log
params.sweepDirection = 1; % + 1 for up sweep, -1 for downsweep
params.buffdur_ms   = 250; 

% Level
params.level_f2_dB      = 65;
params.level_f1_dB      = 55; 

% Presentation: trials per run (swept) or per F2 (discrete) when
% auto_stop is off. With auto_stop on, minTrials to maxTrials.
params.trials         = 12; 

% Auto Collect parameters
params.auto_stop = false; 
params.SNRcriterion = 6; 
params.maxTrials = 50; 
params.minTrials = 12; 
params.ThrowAway = 1;   % not used by dpoae_run (it passes throwAway = 0)
params.windowDuration_ms = 250; 
params.noisefreqs_multiplier = 1 + -1*params.sweepDirection .* [.1:.02:.16]; 

% Acquisition
params.fs                 = 48828.125;     % TDT standard

% Recording and analysis
% Probe mic amplifier dial (x1, x10, ...). The fixed 10x stage, the bare mic
% sensitivity and the volts-to-pascals conversion live in the config
% (mic_volts_to_pa), so DPOAE, the probe cal and the ear cal agree.
params.mic_gain_dial = 10;

% Fitted amplitude in volts at the RZ6 input -> re 20 uPa
params.VtoSPL = mic_volts_to_pa(1, config_load(), params.mic_gain_dial) / 20e-6;

% The old literals (gain 20 dB, 500 mV/Pa, which assumed the dial at x10)
% should agree with the config. If they do not, say so.
legacy_vtospl = (1 / (db2mag(20) * 500e-3)) / 20e-6;
if abs(20 * log10(params.VtoSPL / legacy_vtospl)) > 0.5
    warning('dpoae_default_params:vtosplChanged', ...
        ['VtoSPL from the config differs from the old literals by %.1f dB ' ...
         '(config mic sensitivity / amp gain vs 500 mV/Pa with a x10 dial). ' ...
         'Levels will differ from earlier DPOAE runs.'], ...
        20 * log10(params.VtoSPL / legacy_vtospl));
end
params.npoints = 512; 

% Artifact rejection — placeholder
params.artifact_reject    = false;
params.artifact_thresh  = 40;         % how to determine what to toss, ignored if above is false

% Display
params.amplitude_window_dB = [-30 80 ]; 

% testing mode
params.stub_mode = false;   % set to true for testing without hardware
