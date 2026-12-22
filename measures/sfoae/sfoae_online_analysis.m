function [result, done] = sfoae_online_analysis(buffs, stim_info, params)
% SFOAE_ONLINE_ANALYSIS  LSF analysis of swept SFOAEs (suppression residual).
%
% Called after each trial with every trial so far.
%
% Inputs:
%   buffs     .probe .supp .both  [n_trials x n_samples] mic volts
%             .flip               [n_trials x 1] suppressor polarity (+1/-1)
%   stim_info from sfoae_make_stimulus
%   params    SFOAE params
%
% METHOD (as dpoae_online_analysis, with the probe phase as the model):
%   residual = probe + supp - both, per trial
%   artifact rejection: per-trial fit at the probe phase; a window more
%     than 3 SD above the median across trials is NaN'd (centre 20%)
%   the clean residual is averaged and fitted at the probe phase (SFOAE)
%   and at noisefreqs_multiplier x the probe phase (noise floor: mean of
%   the magnitudes, as DPOAE).
%   Probe and suppressor levels are read back from the probe-alone
%   average and the polarity-corrected suppressor-alone average.
%
% Outputs:
%   result .freq_probe .freq_supp   Hz
%          .sf_amp_dB .noise_amp_dB .probe_amp_dB .supp_amp_dB
%                                   dB re 20 uPa RMS
%          .sf_phase_rad            SFOAE phase re the probe (cosine)
%          .SNR                     sf_amp_dB - noise_amp_dB
%          .n_trials .n_rejected_windows .stim_type .level_ref
%   done   true when the trial count or auto-stop criterion is met

n_trials  = size(buffs.probe, 1);
npoints   = params.npoints;
windowdur = params.windowDuration_ms / 1000;
nearfreqs = params.noisefreqs_multiplier(:)';
VtoSPL    = params.VtoSPL;

t     = stim_info.t;
phiP  = 2 * pi * stim_info.phi_probe_inst;
phiS  = 2 * pi * stim_info.phi_supp_inst;

%% --- Frequencies and the times they occur ---

if params.sweepDirection == -1
    f_start = params.max_f_hz;
    f_end   = params.min_f_hz;
else
    f_start = params.min_f_hz;
    f_end   = params.max_f_hz;
end

if strcmp(params.scale, 'log')
    freq_probe = 2 .^ linspace(log2(f_start), log2(f_end), npoints);
    t_freq     = log2(freq_probe / f_start) / params.speed + stim_info.buffdur;
else
    freq_probe = linspace(f_start, f_end, npoints);
    t_freq     = (freq_probe - f_start) / params.speed + stim_info.buffdur;
end
freq_supp = freq_probe - params.supp_offset_hz;

wins   = cell(1, npoints);
tapers = cell(1, npoints);
narrow = cell(1, npoints);
for k = 1:npoints
    wins{k}   = find(t > (t_freq(k) - windowdur/2) & t < (t_freq(k) + windowdur/2));
    tapers{k} = hanning(numel(wins{k}))';
    narrow{k} = find(t > (t_freq(k) - windowdur * 0.1) & t < (t_freq(k) + windowdur * 0.1));
end

%% --- Residual and artifact rejection ---

resid_trials = buffs.probe + buffs.supp - buffs.both;

sf_ar = zeros(n_trials, npoints);
for k = 1:npoints
    win   = wins{k};
    taper = tapers{k};
    model = [cos(phiP(win)) .* taper; -sin(phiP(win)) .* taper];
    c     = model' \ (resid_trials(:, win) .* taper)';     % 2 x n_trials
    sf_ar(:, k) = abs(complex(c(1, :), c(2, :)))';
end

clean = resid_trials;
n_rej = 0;
if n_trials >= 2
    thr = median(sf_ar, 1) + 3 * std(sf_ar, 0, 1);
    for k = 1:npoints
        bad = sf_ar(:, k) > thr(k);
        clean(bad, narrow{k}) = NaN;
        n_rej = n_rej + nnz(bad);
    end
end

SF    = mean(clean, 1, 'omitnan');
avgP  = mean(buffs.probe, 1);
avgS  = mean(buffs.supp .* buffs.flip(:), 1);   % undo the polarity alternation

%% --- LSF ---

n_nf    = numel(nearfreqs);
sf_c    = complex(zeros(npoints, 1));
noise_m = zeros(npoints, n_nf);
probe_c = complex(zeros(npoints, 1));
supp_c  = complex(zeros(npoints, 1));

for k = 1:npoints
    win   = wins{k};
    taper = tapers{k};

    mP = [cos(phiP(win)) .* taper; -sin(phiP(win)) .* taper];
    mS = [cos(phiS(win)) .* taper; -sin(phiS(win)) .* taper];

    c = mP' \ (SF(win) .* taper)';
    sf_c(k) = complex(c(1), c(2));

    rows = zeros(2 * n_nf, numel(win));
    for nf = 1:n_nf
        rows(2*nf - 1, :) =  cos(nearfreqs(nf) * phiP(win)) .* taper;
        rows(2*nf,     :) = -sin(nearfreqs(nf) * phiP(win)) .* taper;
    end
    cn = rows' \ (SF(win) .* taper)';
    noise_m(k, :) = abs(complex(cn(1:2:end), cn(2:2:end)))';

    c = mP' \ (avgP(win) .* taper)';
    probe_c(k) = complex(c(1), c(2));
    c = mS' \ (avgS(win) .* taper)';
    supp_c(k) = complex(c(1), c(2));
end

toDb = @(a) 20 * log10(a .* VtoSPL ./ sqrt(2));
sf_amp_dB    = toDb(abs(sf_c))';
noise_amp_dB = toDb(mean(noise_m, 2))';
probe_amp_dB = toDb(abs(probe_c))';
supp_amp_dB  = toDb(abs(supp_c))';
SNR          = sf_amp_dB - noise_amp_dB;

%% --- Stop criterion (same banding as DPOAE / Run_SFswept_Auto) ---

if params.auto_stop
    edges       = 2 .^ linspace(log2(params.min_f_hz), log2(params.max_f_hz), 21);
    bandEdges   = edges(2:2:end-1);
    centerFreqs = edges(3:2:end-2);
    SNR_band = nan(numel(centerFreqs), 1);
    for z = 1:numel(centerFreqs)
        band = freq_probe >= bandEdges(z) & freq_probe < bandEdges(z+1);
        if any(band)
            SNR_band(z) = mean(SNR(band));
        end
    end
    SNR_band = SNR_band(~isnan(SNR_band));
    done = (n_trials >= params.minTrials && ~isempty(SNR_band) && ...
            all(SNR_band >= params.SNRcriterion)) || n_trials >= params.maxTrials;
else
    done = n_trials >= params.trials;
end

%% --- Package ---

result.freq_probe         = freq_probe;
result.freq_supp          = freq_supp;
result.sf_amp_dB          = sf_amp_dB;
result.sf_phase_rad       = angle(sf_c)';
result.noise_amp_dB       = noise_amp_dB;
result.probe_amp_dB       = probe_amp_dB;
result.supp_amp_dB        = supp_amp_dB;
result.SNR                = SNR;
result.n_trials           = n_trials;
result.n_rejected_windows = n_rej;
result.stim_type          = 'swept';
result.level_ref          = 'dB re 20 uPa RMS';
end
