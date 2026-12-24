function g = memr_stim_geometry(params)
% MEMR_STIM_GEOMETRY  Sample counts of the swept MEMR stimulus.
%
% Used by memr_make_stimulus (to build it) and memr_validate_params (to
% check it fits), so the two cannot disagree about the layout.
%
% The swept stimulus is a train of equal-length CHUNKS. One chunk is
%
%     [ pad | click window | elicitor burst ]
%
% The click sits inside the click window, and the elicitor burst follows
% it. So the click in chunk c is preceded by the burst in chunk c-1. That
% is the burst that can have moved the middle ear muscle before the click
% is measured.
%
% The train is  n_baseline  chunks with no elicitor, then  2*K  sweep
% chunks: K with the burst level rising, K with it falling.
%
% Output fields (all sample counts are whole numbers):
%   .click_win_samps            click window length (made even)
%   .click_first_sample_in_win  index in the window of the first click sample
%   .pad_samps, .burst_samps, .chunk_samps
%   .n_up_chunks                K, sweep chunks in the rising half
%   .n_sweep_chunks             2*K
%   .n_baseline                 baseline chunks (no elicitor)
%   .n_chunks                   n_baseline + 2*K
%   .half_samps                 K * chunk_samps, one half of the ramp
%   .n_samples                  n_chunks * chunk_samps, the whole stimulus

fs = params.fs;

win = ceil(params.click_win_dur_ms * 1e-3 * fs);
if mod(win, 2) ~= 0
    win = win + 1;                      % even number of samples
end

g.click_win_samps           = win;
g.click_first_sample_in_win = floor(win / 3);   % silence before the click onset
g.pad_samps                 = params.pad_samps;
g.burst_samps               = ceil(params.elic_duration_ms .* fs .* 1e-3);
g.chunk_samps               = g.pad_samps + g.click_win_samps + g.burst_samps;

half_target     = ceil(params.total_duration_s * fs);
g.n_up_chunks   = round(half_target / g.chunk_samps);   % K
g.n_sweep_chunks = 2 * g.n_up_chunks;
g.n_baseline    = params.n_baseline_clicks;
g.n_chunks      = g.n_baseline + g.n_sweep_chunks;
g.half_samps    = g.n_up_chunks * g.chunk_samps;
g.n_samples     = g.n_chunks * g.chunk_samps;

end
