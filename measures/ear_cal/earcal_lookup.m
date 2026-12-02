function [ec, path, info] = earcal_lookup(save_dir, cfg, tdt, ear, driver, opts)
% EARCAL_LOOKUP  The ear calibration a measure should use right now.
%
% Returns the newest click ear cal in this session for the given ear that
% includes the given driver, passed its checks, is not a stub, and still
% matches the equipment and level reference. An ear cal describes one
% probe insertion in one animal, so it is only looked up in the current
% session folder.
%
% What is NOT checked: the caller's delay compensation. FPL and SPL are
% magnitudes of the acoustic output per volt, and earcal_compute already
% required the ear measurement and probe cal to share one delay setting.
% A measure recording with a different delay setting still gets the right
% stimulus level.
%
% opts.file pins a specific file (e.g. "Load existing" in the GUI). It must
% be in this session and still compatible, but age is not enforced,
% matching probecal_lookup's pinned behaviour.
%
% Inputs:
%   save_dir - session folder
%   cfg      - struct from config_load
%   tdt      - struct from tdt_init, or [] (stub: nominal fs)
%   ear      - 'Right' or 'Left' (first letter used)
%   driver   - probe driver the stimulus will play through (1 or 2)
%   opts     - optional struct:
%       .file           pinned file path
%       .allow_stub     accept stub cals (testing only)        default false
%       .allow_failed   accept cals whose checks failed         default false
%       .max_age_hours  reject older cals (not for pinned)      default Inf
%       .probe_cal_path path of the probe cal in use now. If the field is
%                       absent, probecal_lookup is called to find it. Used
%                       only to warn when the ear cal was made with a
%                       different probe cal.
%
% Outputs:
%   ec    - the ear cal (run.result from the file), or [] if none is usable
%   path  - its file, or ''
%   info  - .source      'pinned', 'latest' or 'none'
%           .driver_col  column of ec for the requested driver
%           .message     one line for the operator
%           .warnings    cellstr: usable, but worth knowing
%           .rejected    struct array (.path, .reasons) of newer files skipped
%           .unreadable  cellstr of matching files that could not be read

if nargin < 6
    opts = struct();
end

allow_stub   = getOpt(opts, 'allow_stub',    false);
allow_failed = getOpt(opts, 'allow_failed',  false);
max_age_h    = getOpt(opts, 'max_age_hours', Inf);
pinned       = getOpt(opts, 'file',          '');

ear_letter = upper(char(ear));
ear_letter = ear_letter(1);
if ~ismember(ear_letter, {'R', 'L'})
    error('earcal_lookup:badEar', 'ear must be ''Right'' or ''Left'' (got ''%s'').', ear);
end
if ~isscalar(driver) || driver ~= round(driver) || driver < 1
    error('earcal_lookup:badDriver', 'driver must be a positive integer.');
end

if isempty(tdt)
    fs = cfg.hardware.fs_record_hz;
else
    fs = tdt.fs;
end

ec   = [];
path = '';
info = struct('source', 'none', 'driver_col', NaN, 'message', '', ...
              'warnings', {{}}, ...
              'rejected', struct('path', {}, 'reasons', {}), ...
              'unreadable', {{}});

check = @(e) checkCandidate(e, cfg, fs, ear_letter, driver, ...
                            allow_stub, allow_failed);

%% --- Pinned file ---

if ~isempty(pinned)
    if ~exist(pinned, 'file')
        error('earcal_lookup:pinnedMissing', 'Pinned ear cal does not exist: %s', pinned);
    end
    if ~sameFolder(fileparts(pinned), save_dir)
        error('earcal_lookup:notInSession', ...
            ['Pinned ear cal is not in this session folder:\n  %s\n' ...
             'An ear cal describes one insertion in one animal.'], pinned);
    end
    [cand, err] = loadCandidate(pinned);
    if ~isempty(err)
        error('earcal_lookup:pinnedUnreadable', ...
            'Pinned file is not a usable click ear cal (%s): %s', err, pinned);
    end
    reasons = check(cand.ec);
    if ~isempty(reasons)
        error('earcal_lookup:pinnedIncompatible', ...
            'Ear cal %s cannot be used:\n  %s', pinned, strjoin(reasons, '\n  '));
    end
    [ec, path, info] = accept(cand, 'pinned', info, driver, cfg, tdt, opts, allow_stub);
    return
end

%% --- Candidates in this session ---

files = dir(fullfile(save_dir, sprintf('*_EARCAL_%s_D*_run*.mat', ear_letter)));

cands = struct('path', {}, 'ec', {}, 'measured_at', {});
for k = 1:numel(files)
    p = fullfile(files(k).folder, files(k).name);
    [cand, err] = loadCandidate(p);
    if isempty(err)
        cands(end+1) = cand; %#ok<AGROW>
    else
        info.unreadable{end+1} = p;
    end
end

if isempty(cands)
    info.message = sprintf('No click ear cal for the %s ear in this session.', earName(ear_letter));
    return
end

t = NaT(1, numel(cands));
for k = 1:numel(cands)
    t(k) = cands(k).measured_at;
end
[~, order] = sort(t, 'descend');
cands = cands(order);

%% --- Newest usable ---

for k = 1:numel(cands)
    reasons = check(cands(k).ec);
    age_h = hours(datetime('now') - cands(k).measured_at);
    if age_h > max_age_h
        reasons{end+1} = sprintf('too old (measured %s)', ...
            char(cands(k).measured_at, 'yyyy-MM-dd HH:mm')); %#ok<AGROW>
    end

    if isempty(reasons)
        [ec, path, info] = accept(cands(k), 'latest', info, driver, cfg, tdt, opts, allow_stub);
        return
    end

    info.rejected(end+1) = struct('path', cands(k).path, 'reasons', {reasons});
end

[~, name] = fileparts(info.rejected(1).path);
info.message = sprintf('No usable ear cal for the %s ear, driver %d. Newest (%s): %s.', ...
    earName(ear_letter), driver, name, strjoin(info.rejected(1).reasons, '; '));

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function [cand, err] = loadCandidate(p)
cand = [];
err  = '';
try
    S = load(p, 'run');
    if ~isfield(S, 'run')
        error('no run variable');
    end
    r = S.run;
    if ~isfield(r, 'info') || ~strcmpi(r.info.measure_type, 'EARCAL')
        error('not an EARCAL run');
    end
    if ~isfield(r, 'result') || ~isfield(r.result, 'fpl_at_ref_db') || ...
            ~isfield(r.result, 'conditions')
        error('no click ear cal result (legacy or tone-sweep file?)');
    end
    cand.path        = p;
    cand.ec          = r.result;
    cand.measured_at = r.result.conditions.measured_at;
catch e
    err = e.message;
end
end

function reasons = checkCandidate(ec, cfg, fs, ear_letter, driver, allow_stub, allow_failed)
% Everything that changes the acoustic output per volt, or how it was
% converted to pascals, since the cal was made.
reasons = {};
c = ec.conditions;

if upper(c.ear(1)) ~= ear_letter
    reasons{end+1} = sprintf('made for the %s ear', earName(upper(c.ear(1))));
end

col = find(ec.drivers == driver, 1);
if isempty(col)
    reasons{end+1} = sprintf('does not include driver %d (has %s)', driver, mat2str(ec.drivers));
elseif ~allow_failed && ~ec.pass(col)
    reasons{end+1} = sprintf('driver %d did not pass its checks', driver);
end

if ~allow_failed && ~c.probe_cal_ok
    reasons{end+1} = 'its probe cal fit did not pass';
end
if c.stub && ~allow_stub
    reasons{end+1} = 'stub calibration';
end

probe_now = cfg.equipment.probe;
if ~strcmp(c.probe.id, probe_now.id)
    reasons{end+1} = sprintf('made with probe %s; current probe is %s', c.probe.id, probe_now.id);
elseif c.probe.mic_sens_v_per_pa ~= probe_now.mic_sens_v_per_pa || ...
        c.probe.amp_fixed_gain_db ~= probe_now.amp_fixed_gain_db
    reasons{end+1} = 'mic sensitivity or amp gain in config has changed since';
end

if c.ref_peak ~= cfg.calibration.ref_peak || c.mat2volts ~= cfg.hardware.mat2volts
    reasons{end+1} = 'level reference (ref_peak or mat2volts) has changed since';
end

if abs(c.fs - fs) > 1e-6 * fs
    reasons{end+1} = sprintf('made at fs %.4f Hz; current is %.4f Hz', c.fs, fs);
end
end

function [ec, path, info] = accept(cand, source, info, driver, cfg, tdt, opts, allow_stub)
ec   = cand.ec;
path = cand.path;
c    = ec.conditions;

info.source     = source;
info.driver_col = find(ec.drivers == driver, 1);

[~, name] = fileparts(path);
info.message = sprintf('Using ear cal %s (%s ear, driver %d, target %s, measured %s).', ...
    name, earName(upper(c.ear(1))), driver, ec.target, char(cand.measured_at, 'HH:mm'));

if ~ec.pass(info.driver_col)
    info.warnings{end+1} = sprintf('Driver %d of this ear cal did not pass its checks.', driver);
end

% --- Was it made with the probe cal in use now? ---
if isfield(opts, 'probe_cal_path')
    pc_path = opts.probe_cal_path;
    pc_msg  = '';
else
    try
        current = probecal_current_conditions(cfg, tdt, c.delay_comp);
        [~, pc_path, pinfo] = probecal_lookup(cfg, current, struct('allow_stub', allow_stub));
        pc_msg = pinfo.message;
    catch e
        info.warnings{end+1} = sprintf('Could not check the current probe cal: %s', e.message);
        return
    end
end

if isempty(pc_path)
    info.warnings{end+1} = sprintf( ...
        'No probe cal is usable now (%s). This ear cal was made with %s.', ...
        pc_msg, c.probe_cal_file);
elseif ~strcmp(pc_path, c.probe_cal_file)
    info.warnings{end+1} = sprintf( ...
        ['This ear cal was made with probe cal %s, but the current one is %s. ' ...
         'If the probe was recalibrated because something changed, redo the ear cal.'], ...
        c.probe_cal_file, pc_path);
end
end

function tf = sameFolder(a, b)
strip = @(s) regexprep(char(s), '[\\/]+$', '');
tf = strcmp(strip(a), strip(b));
end

function s = earName(letter)
if letter == 'R'
    s = 'right';
else
    s = 'left';
end
end

function v = getOpt(opts, name, default)
if isfield(opts, name) && ~isempty(opts.(name))
    v = opts.(name);
else
    v = default;
end
end
