function noise = memr_make_nb_noise(bw, fc, tmax, fs)
% MEMR_MAKE_NB_NOISE  Band-limited noise with flat magnitude and random phase.
%
% This is the lab's makeNBNoiseFFT as used for swept MEMR ("EDITED FOR SWEPT
% NOISE, NO RAMPING"), unchanged, under a MEMR name. The archive has two
% different functions both called makeNBNoiseFFT (this one, and a ramped one
% with a rampSize argument for discrete MEMR); only one of them can be on the
% path at a time, so this copy cannot be shadowed.
%
%   noise = memr_make_nb_noise(bw, fc, tmax, fs)
%     bw   - bandwidth of noise in Hz (two-sided)
%     fc   - center frequency in Hz
%     tmax - duration in seconds
%     fs   - sample rate
%
% RMS is 0.1 always (-20 dB re 1). The output has numel(0:1/fs:tmax)
% samples, which is one more than tmax*fs in the usual case, so callers
% that need an exact length take the first n samples.

fmin = fc - bw / 2;
fmax = fc + bw / 2;

t = 0:(1 / fs):(tmax);

%% Making Noise

fstep = 1 / tmax;                       % frequency bin size

hmin = ceil(fmin / fstep);
hmax = floor(fmax / fstep);

phase = rand(hmax - hmin + 1, 1) * 2 * pi;

noiseF = zeros(numel(t), 1);
noiseF(hmin:hmax) = exp(1j * phase);
noiseF((end - hmax + 1):(end - hmin + 1)) = exp(-1 * 1j * phase);

noise = ifft(noiseF, 'symmetric');
noiserms = rms(noise);
noise = (noise / noiserms) * 0.1;

end
