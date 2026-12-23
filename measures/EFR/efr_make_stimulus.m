function [stim, stim_info] = efr_make_stimulus(params, ref_peak)
% EFR_MAKE_STIMULUS  Generate a modulated stimulus or read in a wav file.
%
% Inputs:
%   params   - ABR params struct from abr_default_params
%   ref_peak - digital peak to normalize to
%              (default config.calibration.ref_peak)
%
% Outputs:
%   stim      - [n x 1] stimulus waveform, peak = ref_peak
%   stim_info - diagnostic fields, saved with each run

if nargin < 2 || isempty(ref_peak)
    cfg      = config_load();
    ref_peak = cfg.calibration.ref_peak;
end

fs = params.fs;

%% --- Build the base waveform (before level scaling) ---

switch lower(params.stim_type)

    case 'wav'
        stim  = load_wav(params, fs);                                 

    case 'sam'
        stim  = make_sam_tone(params, fs);                                %%%%%

    case 'ram'
        stim  = make_ram_tone(params, fs);

    otherwise
        error('efr_make_stimulus:unknownType', ...
            'Unknown stim_type: %s. Use wav, sam, or ram.', ...
            params.stim_type);
end

stim = stim(:); 

%% --- Normalize to the reference peak ---

peak = max(abs(stim));

if peak == 0
    error('abr_make_stimulus:zeroStimulus', ...
        'Generated stimulus is all zeros. Check stim_type and parameters.');
end


stim = stim * (ref_peak / peak); % this is the final output stim, needs to get attenuation, buffer, calibration still. 

%% --- Diagnostic info ---

stim_info.stim_type     = params.stim_type;
stim_info.n_samples     = numel(stim); 
stim_info.duration_ms   = numel(stim)/fs *1000; 
stim_info.ref_peak      = ref_peak; 

end


%% =========================================================
%  LOCAL FUNCTIONS - for creating the different types of stimuli
%% =========================================================

function s = load_wav(params, fs)
    % if loading a wav file, assume it's positive polarity and assume that
    % all ramping etc is already in place. 

    % TODO: Currently only reading wav files from the folder in efr, but
    % may want to have option for project specific files to be called. 

    if isempty(params.wav_file) || ~exist(['./wav/' params.wav_file], 'file')
        error('efr_make_stimulus:missingWavFile', ...
            'wav_file not set or file not found: %s', params.wav_file);
    end

    [s, fs_file] = audioread(['./wav/' params.wav_file]);
    s = s(:, 1);   % mono
    if fs_file ~= fs
        s = resample(s, round(fs), round(fs_file));
        warning('efr_make_stimulus:wavResampled', ...
            'wav resampled from %g to %g Hz', fs_file, fs);
    end
end


function s = make_sam_tone(params, fs)
    t = (0:1/fs:params.duration_s)';
    tone = sin(2*pi*params.carrier_frequency_hz*t);
    env = cos(2*pi*params.mod_frequency_hz*t);
    M = (1-params.mod_depth)/(1+params.mod_depth);
    
    % Raised cosine envelope oscillates between M (floor) and 1 (peak)
    envelope = M + (1 - M) .* (0.5 - 0.5 * env);
    
    % Apply envelope to carrier
    s = envelope .* tone;

    % TODO: NEEDS RAMPING
end


function s = make_ram_tone(params, fs)
    t = (0:1/fs:params.duration_s)';
    tone = sin(2*pi*params.carrier_frequency_hz*t);
    env = square(2*pi*params.mod_frequency_hz*t, params.duty_cycle_pct);
    M = (1-params.mod_depth)/(1+params.mod_depth);
    
    % Raised cosine envelope oscillates between M (floor) and 1 (peak)
    envelope = M + (1 - M) .* (0.5 - 0.5 * env);
    
    % Apply envelope to carrier
    s = envelope .* tone;
    
    % TODO: NEEDS RAMPING

end