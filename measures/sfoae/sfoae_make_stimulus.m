function [stim_out, stim_info] = sfoae_make_stimulus(params)
% SFOAE_MAKE_STIMULUS  Swept probe and suppressor for SFOAEs.
%
% The probe phase is built exactly as the swept DPOAE f2 (and as
% Make_SFswept): a constant-frequency buffer, the sweep, a second buffer.
% The suppressor is the probe shifted down by supp_offset_hz:
%   phi_supp = phi_probe - supp_offset_hz * t        (cycles)
%
% Both waveforms are ramped and normalised to the calibration ref_peak;
% cal_apply_stimulus applies the level.
%
% Outputs:
%   stim_out  .probe .supp  [1 x n] waveforms, .t (s), .fs, .n_stim
%   stim_info .phi_probe_inst .phi_supp_inst  cycles, per sample
%             .probe_inst_hz  .supp_inst_hz   Hz, per sample (column),
%                                             for cal_apply_stimulus
%             .t (s) .buffdur (s) .ref_peak .stim_type .fs

fs = params.fs;

if ~strcmpi(params.stim_type, 'swept')
    error('sfoae_make_stimulus:unknownType', ...
        'Unknown stim_type: %s. SFOAE supports swept only.', params.stim_type);
end

[phiP, t] = sweepPhase(params, fs);
phiS = phiP - params.supp_offset_hz * t;

ramp = params.rise_fall_ms / 1000;
yP = rampsound(cos(2 * pi * phiP), fs, ramp);
yS = rampsound(cos(2 * pi * phiS), fs, ramp);

cfg_cal  = config_load();
ref_peak = cfg_cal.calibration.ref_peak;
yP = yP * (ref_peak / max(abs(yP(:))));
yS = yS * (ref_peak / max(abs(yS(:))));

stim_out.probe  = yP;
stim_out.supp   = yS;
stim_out.t      = t;
stim_out.fs     = fs;
stim_out.n_stim = numel(yP);

stim_info.phi_probe_inst = phiP;
stim_info.phi_supp_inst  = phiS;
stim_info.probe_inst_hz  = instFreq(phiP, fs);
stim_info.supp_inst_hz   = instFreq(phiS, fs);
stim_info.t              = t;
stim_info.buffdur        = params.buffdur_ms / 1000;
stim_info.ref_peak       = ref_peak;
stim_info.stim_type      = 'swept';
stim_info.fs             = fs;
end

%% =========================================================
%  LOCAL FUNCTIONS
%% =========================================================

function [phi, t] = sweepPhase(params, fs)
% Probe phase in cycles. Same construction as make_swept_dp.
if params.sweepDirection == -1
    f_start = params.max_f_hz;
    f_end   = params.min_f_hz;
elseif params.sweepDirection == 1
    f_start = params.min_f_hz;
    f_end   = params.max_f_hz;
else
    error('sfoae_make_stimulus:unknownSweepDirection', ...
        'Unknown direction: %g. Use -1 (downsweep) or 1 (upsweep).', params.sweepDirection);
end

buffdur = params.buffdur_ms / 1000;
if strcmp(params.scale, 'log')
    dur = log2(params.max_f_hz / params.min_f_hz) / abs(params.speed) + 2 * buffdur;
else
    dur = abs(f_start - f_end) / abs(params.speed) + 2 * buffdur;
end

t = 0:(1/fs):(dur - 1/fs);

buffinst1     = find(t < buffdur, 1, 'last');
buffinst2     = find(t > (dur - buffdur), 1, 'first');
buffdur_exact = t(buffinst1);

start_seg = f_start * t(1:buffinst1);
if strcmp(params.scale, 'log')
    phi = f_start * (2.^((t - buffdur_exact) * params.speed) - 1) / ...
          (params.speed * log(2)) + start_seg(end);
else
    phi = f_start * (t - buffdur_exact) + ...
          params.speed * ((t - buffdur_exact).^2) / 2 + start_seg(end);
end
end_seg = f_end * t(1:(numel(t) - buffinst2 + 1)) + phi(buffinst2);
phi(1:buffinst1)   = start_seg;
phi(buffinst2:end) = end_seg;
end

function y = rampsound(x, fs, risetime)
% dpss ramp (Hari Bharadwaj), as in dpoae_make_stimulus
Nramp = ceil(fs * risetime * 2) + 1;
w = dpss(Nramp, 1, 1);
w = w - w(1);
w = w / max(w);
half = ceil(Nramp / 2);
wbig = [w(1:half); ones(numel(x) - 2 * half, 1); w((end - half + 1):end)];
if size(x, 1) == numel(x)
    y = x .* wbig;
else
    y = x .* wbig';
end
end

function f = instFreq(phi_cycles, fs)
d = diff(phi_cycles(:));
f = [d; d(end)] * fs;
end
