function [stim_out, stim_info] = memr_make_stimulus(params)
% MEMR_MAKE_STIMULUS  Generate the MEMR click train and elicitor noise.
%
% Ported from Make_sweptMEMR_stim, with the same numbers: same chunk
% layout, same click, same noise, same level sweep, same masking. What
% differs is only packaging: it takes params, returns [stim_out, stim_info]
% in the shared structure, and opens no figure.
%
% LEVELS ARE SET OUTSIDE. The waveforms are level-independent. The click is
% at ref_peak (0.95). The elicitor is the original's: noise of rms 0.1 times
% the sweep shape, whose top amplitude is ref_peak (0.95), so the loudest
% burst has rms 0.095 digital (peak about 0.4). The attenuators set the rest.
% Because that is not peak-normalized to ref_peak, cal_apply_stimulus will
% note it in its warnings for the elicitor; that is expected.
%
% SWEPT stimulus (layout in memr_stim_geometry): a train of chunks
% [ pad | click window | elicitor burst ]. The first n_baseline chunks
% have no elicitor. Then the burst level rises over K chunks and falls over
% K chunks. Each click is preceded by the burst of the chunk before it.
%
% Outputs:
%   stim_out.ch1   [n x 1]                      click train, driver 1 (output A)
%   stim_out.ch2   [n x (trials+ThrowAway)]     elicitor noise, driver 2 (output B).
%                  A new noise every trial. The first ThrowAway columns are
%                  played and discarded, as in the original.
%   stim_out.t     [1 x n]                      seconds
%   stim_out.fs, stim_out.n_samples
%
%   stim_info      what analysis and the run file need:
%     .t, .fs, .geometry (memr_stim_geometry)
%     .h                   [2*half_samps x 1] sweep amplitude, top = ref_peak
%                          (the original's stim.h)
%     .h_db                [2*half_samps x 1] sweep level, dB re the top (<= 0)
%     .chunk_start         [1 x n_chunks] first sample of each chunk
%     .click_win_start     [1 x n_chunks] first sample of each click window
%     .click_onset         [1 x n_chunks] first sample of each click
%     .burst_start         [1 x n_chunks] first sample after each click window
%                          (that sample is masked too, as in the original)
%     .chunk_rel_db        [1 x n_chunks] level of each chunk, dB re the top: the
%                          mean of h_db over the WHOLE chunk, as the original's
%                          analysis does (it takes the rms of the dB curve over
%                          the chunk, which is the same to 0.01 dB). NaN in baseline.
%     .click_prev_rel_db   [1 x n_chunks] level paired with each click: the chunk
%                          BEFORE it. NaN for the n_baseline+1 baseline clicks.
%     .click_is_baseline   [1 x n_chunks] logical
%     .click_is_up         [1 x n_chunks] logical, paired level is in the rising half
%     .n_throwaway, .n_trials, .ref_peak, .level_range_db
%     .elic_fc, .elic_bandwidth_hz, .elic_top_rms_digital
%
% The elicitor's absolute level is NOT here: it needs the attenuation or the
% calibration. See memr_run.

err = memr_validate_params(params);
if ~isempty(err)
    error('memr_make_stimulus:invalidParams', '%s', err);
end

cfg      = config_load();
ref_peak = cfg.calibration.ref_peak;

switch lower(params.stim_type)

    case 'swept'
        [stim_click, stim_noise, stim_info] = make_swept_memr(params, ref_peak);

    otherwise
        error('memr_make_stimulus:unknownType', ...
            'Unknown or unsupported stim_type: %s. Use swept.', params.stim_type);
end

%% --- Package output ---

stim_out.ch1       = stim_click;
stim_out.ch2       = stim_noise;
stim_out.t         = stim_info.t;
stim_out.fs        = stim_info.fs;
stim_out.n_samples = stim_info.geometry.n_samples;

end


%% =========================================================
%  LOCAL FUNCTIONS
%% =========================================================

function [stim_click, stim_noise, stim_info] = make_swept_memr(params, ref_peak)

fs = params.fs;
g  = memr_stim_geometry(params);

%% Generate a single click
% click window of g.click_win_samps, click starting at sample
% floor(window/3), click_samps long, all at ref_peak (0.95 in the original).

click = zeros(g.click_win_samps, 1);
startSample = g.click_first_sample_in_win;
click(startSample : startSample + (params.click_samps - 1)) = ref_peak;

%% Generate noise shape

h = linspace(0, params.level_range_db, g.half_samps)';
h(1) = eps;
h = [h; flipud(h)];
h = 10 .^ (h / 20);                   % noise amplitude in linear units
h = h / max(abs(h)) * ref_peak;       % rescale so the top is ref_peak (0.95)

%% Make the click train

longclick = zeros(g.chunk_samps, 1);  % room for the pad, click window and noise burst
longclick(g.pad_samps + (1:numel(click)), 1) = click;

clicksPerTrain = g.n_sweep_chunks;
clickTrain = repmat(longclick, 1, clicksPerTrain);
clickTrain = clickTrain(:);

%% Generate noise
% One column per trial, plus the discarded ThrowAway trials at the start.

rows = size(h, 1);
cols = params.trials + params.ThrowAway;

noise = zeros(rows, cols);
for m = 1:cols
    noise_temp = memr_make_nb_noise(params.elic_bandwidth_hz, params.elic_fc, rows / fs, fs);
    if size(noise_temp, 1) < rows
        error('memr_make_stimulus:noiseLength', ...
            'Noise generator returned %d samples, need %d.', size(noise_temp, 1), rows);
    end
    noise(:, m) = noise_temp(1:rows, 1);   % the generator takes seconds, so it can round
end

Noise = noise .* h;                    % multiply the noise by the shaping

%% Take out chunks for the click

clickIndex = g.pad_samps + (1:numel(longclick):rows);   % where the click windows start

Mask = ones(size(Noise));

for ii = clickIndex
    Mask(ii - g.pad_samps : ii + numel(click), :) = 0;
end

Noise_masked = Noise .* Mask;

baseline_clicktrain = repmat(longclick, g.n_baseline, 1);   % baseline clicks at the start

%% Final versions of the stimuli with the baseline added

C = [baseline_clicktrain; clickTrain];

N = zeros(numel(C), cols);
N(numel(baseline_clicktrain) + (1:rows), :) = Noise_masked;

stim_click = C;
stim_noise = N;

%% Bookkeeping for analysis

c = 1:g.n_chunks;
chunk_start     = (c - 1) * g.chunk_samps + 1;
click_win_start = chunk_start + g.pad_samps;
click_onset     = click_win_start + g.click_first_sample_in_win - 1;
burst_start     = click_win_start + g.click_win_samps;

h_db = 20 * log10(h / max(h));         % dB re the top, <= 0

% Level of each sweep chunk: mean of the dB curve over the whole chunk.
chunk_rel_db = nan(1, g.n_chunks);
for j = 1:g.n_sweep_chunks
    idx = (j - 1) * g.chunk_samps + (1:g.chunk_samps);
    chunk_rel_db(g.n_baseline + j) = mean(h_db(idx));
end

% The click in chunk c follows the burst in chunk c-1. The first sweep
% chunk's click follows no burst, so it joins the baseline clicks.
click_prev_rel_db = [NaN, chunk_rel_db(1:end-1)];
click_is_baseline = ~isfinite(click_prev_rel_db);

click_is_up = false(1, g.n_chunks);
sweep_chunk_before = c - 1 - g.n_baseline;      % sweep chunk whose burst precedes this click
click_is_up(~click_is_baseline) = ...
    sweep_chunk_before(~click_is_baseline) <= g.n_up_chunks;

% Loudest burst, digital, as a sanity number for the cal. Starts two
% samples past the window: the original masks one sample beyond it.
top_idx = g.n_baseline * g.chunk_samps + (g.n_up_chunks - 1) * g.chunk_samps ...
          + g.pad_samps + g.click_win_samps + 1 + (1:(g.burst_samps - 1));
elic_top_rms = mean(sqrt(mean(stim_noise(top_idx, :) .^ 2, 1)));

%% stim_info

stim_info.fs                   = fs;
stim_info.t                    = (0:g.n_samples - 1) / fs;      % seconds
stim_info.geometry             = g;
stim_info.h                    = h;
stim_info.h_db                 = h_db;
stim_info.chunk_start          = chunk_start;
stim_info.click_win_start      = click_win_start;
stim_info.click_onset          = click_onset;
stim_info.burst_start          = burst_start;
stim_info.chunk_rel_db         = chunk_rel_db;
stim_info.click_prev_rel_db    = click_prev_rel_db;
stim_info.click_is_baseline    = click_is_baseline;
stim_info.click_is_up          = click_is_up;
stim_info.n_baseline_clicks    = g.n_baseline;
stim_info.clicks_per_sweep     = clicksPerTrain;
stim_info.n_throwaway          = params.ThrowAway;
stim_info.n_trials             = params.trials;
stim_info.ref_peak             = ref_peak;
stim_info.level_range_db       = params.level_range_db;
stim_info.elic_fc              = params.elic_fc;
stim_info.elic_bandwidth_hz    = params.elic_bandwidth_hz;
stim_info.elic_top_rms_digital = elic_top_rms;
end
