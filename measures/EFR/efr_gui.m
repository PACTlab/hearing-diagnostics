function efr_gui(save_dir, metadata)
% EFR_GUI  Main EFR data collection window.
% Launches session selection first, then opens main acquisition window.

if nargin < 2; metadata = []; end
if nargin < 1; save_dir = ''; end

%% --- Session ---
% Lets you create (or reload) the session file to save everything to
% Reads from launcher if used to get to abr_gui()
if isempty(save_dir)
    [save_dir, metadata] = session_load_or_create();
    if isempty(save_dir); return; end
end

%% --- Load the General Config --- 
cfg = config_load();

%% --- Default params ---
% if lab_default project, use the params in this folder, otherwise, use the
% params in the project folder. If no params in the project folder, use
% lab_defaults.
params = project_load_defaults('efr', metadata.project);

default_levels_str = strjoin(arrayfun(@num2str, params.levels_dbspl, ...
    'UniformOutput', false), ', ');

%% --- Connect with TDT

if params.stub_mode
    tdt = [];
    fprintf('params.stub_mode is true — skipping TDT connection.\n');
else
    tdt = tdt_init(cfg, 'ephys');
end

%% --- Load calibration ---

% Ear cal starts empty — loaded later if run
ear_cal = [];

%% --- State ---

state.running  = false;
state.stop_req = false;
state.stub_mode = isempty(tdt); 
state.t_shift_ms = 0;   % display axis = t_ms - t_shift_ms (set by abr_run)
prevAxes       = {};

% Show stub mode warning in status bar if active
if state.stub_mode
    fprintf('EFR GUI running in stub mode — no hardware connected.\n');
end

%% --- Main figure ---

fig = uifigure(...
    'Name',            sprintf('EFR — %s', metadata.subject_id), ...
    'Position',        [50 225 1200 750], ...
    'CloseRequestFcn', @(~,~) onCloseRequest());

%% ================================================================
%  TOP LEVEL GRID: 3 rows
%  Row 1: subject bar
%  Row 2: control panel
%  Row 3: plots
%% ================================================================

mainGrid = uigridlayout(fig, [3 1]);
mainGrid.RowHeight   = {52, 150, '1x'};
mainGrid.ColumnWidth = {'1x'};
mainGrid.Padding     = [8 8 8 8];
mainGrid.RowSpacing  = 6;

%% ================================================================
%  ROW 1 — Subject bar
%% ================================================================

subjectPanel = uipanel(mainGrid, ...
    'BorderType',      'line', ...
    'BackgroundColor', 'w');
subjectPanel.Layout.Row    = 1;
subjectPanel.Layout.Column = 1;

subGrid = uigridlayout(subjectPanel, [1 10]);
subGrid.ColumnWidth     = {80, 100, 100, 100, 100, 8, 110, 110, 110, '1x'};
subGrid.Padding         = [10 6 10 6];
subGrid.ColumnSpacing   = 12;
subGrid.BackgroundColor = 'w';

% Status indicator
statusLbl = uilabel(subGrid, ...
    'Text',       '● Idle', ...
    'FontSize',   13, ...
    'FontWeight', 'bold', ...
    'FontColor',  [0.5 0.5 0.5]);
statusLbl.Layout.Row    = 1;
statusLbl.Layout.Column = 1;

% Subject info chips — read from metadata
gui_makeInfoChip(subGrid, 'Subject',  metadata.subject_id, 2);
gui_makeInfoChip(subGrid, 'Species',  metadata.species,    3);
gui_makeInfoChip(subGrid, 'Operator', metadata.operator,   4);
gui_makeInfoChip(subGrid, 'Date',     metadata.date,       5);


% Divider
divLbl = uilabel(subGrid, 'Text', '|', 'FontColor', [0.8 0.8 0.8]);
divLbl.Layout.Row    = 1;
divLbl.Layout.Column = 6;

calBadge = gui_cal_badge('Ear Cal', ear_cal); 
earCalLbl = uilabel(subGrid, ...
    'Text',                calBadge.text, ...
    'FontSize',            11, ...
    'HorizontalAlignment', 'center', ...
    'BackgroundColor',     calBadge.badgeColor, ...
    'FontColor',           calBadge.fontColor);
earCalLbl.Layout.Row    = 1;
earCalLbl.Layout.Column = 7;

earCalBtn = uibutton(subGrid, 'Text', 'New Ear Cal', ...
    'ButtonPushedFcn', @(~,~) onEarCal());
earCalBtn.Layout.Row    = 1;
earCalBtn.Layout.Column = 8;

% Divider
divLbl2 = uilabel(subGrid, 'Text', '|', 'FontColor', [0.8 0.8 0.8]);
divLbl2.Layout.Row    = 1;
divLbl2.Layout.Column = 9;

if state.stub_mode
    stubLbl = uilabel(subGrid, ...
        'Text',                '⚠ STUB MODE', ...
        'FontSize',            11, ...
        'FontWeight',          'bold', ...
        'HorizontalAlignment', 'center', ...
        'BackgroundColor',     [0.85 0.20 0.10], ... yellow % [1.0 0.75 0.00]
        'FontColor',           [1.0 1.0 1.0]);    %  white [0.15 0.10 0.00],
    stubLbl.Layout.Row    = 1;
    stubLbl.Layout.Column = 10;
end

% Buttons
btnGrid = uigridlayout(subGrid, [1 2]);
btnGrid.Layout.Row      = 1;
btnGrid.Layout.Column   = 11;
btnGrid.ColumnWidth     = {'1x', '2x'};
btnGrid.Padding         = [0 4 0 4];
btnGrid.ColumnSpacing   = 6;
btnGrid.BackgroundColor = 'w';

quitBtn = uibutton(btnGrid, 'Text', 'Quit ABR', ...
    'FontColor',       [0.8 0.1 0.1], ...
    'ButtonPushedFcn', @(~,~) onCloseRequest());
quitBtn.Layout.Row    = 1;
quitBtn.Layout.Column = 2;

%% ================================================================
%  ROW 2 — Control panel
%% ================================================================

ctrlPanel = uipanel(mainGrid, ...
    'BorderType',      'line', ...
    'BackgroundColor', 'w');
ctrlPanel.Layout.Row    = 2;
ctrlPanel.Layout.Column = 1;

ctrlGrid = uigridlayout(ctrlPanel, [3 12]);
ctrlGrid.RowHeight       = {'1x', '1x', 24};
ctrlGrid.ColumnWidth     = {'1x', '3x', '1x','1x','2x','1x','1x','1x','1x','1x',80,80};
ctrlGrid.Padding         = [10 8 10 6];
ctrlGrid.RowSpacing      = 4;
ctrlGrid.ColumnSpacing   = 8;
ctrlGrid.BackgroundColor = 'w';

% Parameter fields
stimTypeDrop = gui_makeField(ctrlGrid, 'Stimulus Type',              1, 1,  'drop', {'WAV','SAM','RAM'});
stimFile    = gui_makeField(ctrlGrid, 'Wav File', 1, 2, 'drop', {params.wav_file}); 
earDrop      = gui_makeField(ctrlGrid, 'Ear',                  1, 3,  'drop', {'Right','Left'});
polarityDrop = gui_makeField(ctrlGrid, 'Polarity',             1, 4,  'drop', {'Alt','Cond','Rare'});
levelsField  = gui_makeField(ctrlGrid, 'Level series (dB SPL)',1, 5,  'edit', ...
    strjoin(arrayfun(@num2str, params.levels_dbspl, 'UniformOutput', false), ', '));
repsField    = gui_makeField(ctrlGrid, 'Reps (per pol)',       1, 6,  'edit', num2str(params.n_reps));
calTypeDrop  = gui_makeField(ctrlGrid, 'Level units',          1, 7, 'drop', {'Atten','FPL','SPL','None','Allstop'});
calTypeDrop.Value = calTypeItem(params.cal_type);
earCalDrop   = gui_makeField(ctrlGrid, 'Ear cal',              1, 8, 'drop', {'Session','None','File...'});

modFreqField = gui_makeField(ctrlGrid, 'Mod freq (Hz)',     2, 1, 'edit', num2str(params.mod_freq_hz));
depthField   = gui_makeField(ctrlGrid, 'Mod depth (%)',     2, 2, 'edit', num2str(params.mod_depth_pct)); 
carrField    = gui_makeField(ctrlGrid, 'Carrier freq (Hz)', 2, 3, 'edit', num2str(params.carrier_freq_hz));
dutyField    = gui_makeField(ctrlGrid, 'Duty cycle (%)',    2, 4, 'edit', num2str(params.duty_cycle_pct));
riseField    = gui_makeField(ctrlGrid, 'Ramp rise/fall (ms)',    2, 5, 'edit', num2str(params.rise_fall_ms));


runBtn = uibutton(ctrlGrid, ...
    'Text',            '▶  Run', ...
    'BackgroundColor', [0.11 0.62 0.46], ...
    'FontColor',       [0.88 0.96 0.93], ...
    'FontWeight',      'bold', ...
    'ButtonPushedFcn', @(~,~) onRun());
runBtn.Layout.Row    = 1;
runBtn.Layout.Column = 11;

stopBtn = uibutton(ctrlGrid, ...
    'Text',            '■  Stop', ...
    'BackgroundColor', [0.85 0.35 0.18], ...
    'FontColor',       [0.98 0.92 0.89], ...
    'FontWeight',      'bold', ...
    'Enable',          'off', ...
    'ButtonPushedFcn', @(~,~) onStop());
stopBtn.Layout.Row    = 1;
stopBtn.Layout.Column = 12;

% Status bar
statusBar = uilabel(ctrlGrid, ...
    'Text',      'Ready.', ...
    'FontSize',  11, ...
    'FontColor', [0.4 0.4 0.4]);
statusBar.Layout.Row    = 3;
statusBar.Layout.Column = [1 8];

% Params file bar
paramsBar = uilabel(ctrlGrid, ...
    'Text',      sprintf('Parameters from: %s', metadata.project), ...
    'FontSize',  11, ...
    'FontColor', [0.4 0.4 0.4], ...
    'HorizontalAlignment', 'right');
paramsBar.Layout.Row    = 3;
paramsBar.Layout.Column = [9 12];
%% ================================================================
%  ROW 3 — Plots
%% ================================================================

plotGrid = uigridlayout(mainGrid, [1 2]);
plotGrid.Layout.Row    = 3;
plotGrid.Layout.Column = 1;
plotGrid.ColumnWidth   = {'1x', 250};
plotGrid.ColumnSpacing = 6;
plotGrid.Padding       = [0 0 0 0];

%% --- Left col: Current Waveform ---
colors.combined = [0.35 0.10 0.40];   % eggplant
colors.positive = [0.10 0.15 0.45];   % navy blue
colors.negative = [0.55 0.05 0.10];   % deep red

leftGrid = uigridlayout(plotGrid, [2 2]);
leftGrid.Layout.Row    = 1;
leftGrid.Layout.Column = 1;
leftGrid.RowHeight     = {'1x', 120};
leftGrid.ColumnWidth = {400, '1x'};
leftGrid.RowSpacing    = 6;
leftGrid.Padding       = [0 0 0 0];

% Waveform panel
wavePanel = uipanel(leftGrid, ...
    'BorderType',      'line', ...
    'Title',           'Running average', ...
    'BackgroundColor', 'w');
wavePanel.Layout.Row    = 1;
wavePanel.Layout.Column = [1,2];

waveGrid = uigridlayout(wavePanel, [1 1]);
waveGrid.Padding         = [2 2 2 2];
waveGrid.BackgroundColor = 'w';

waveAx = uiaxes(waveGrid, ...
    'XLim',   params.viz_window_ms, ...
    'YLim',   params.amplitude_window_uV, ...
    'Box',    'on', ...
    'FontSize', 11);
waveAx.Layout.Row    = 1;
waveAx.Layout.Column = 1;
xlabel(waveAx, 'Time (ms)');
ylabel(waveAx, 'Amplitude (µV)');
hold(waveAx, 'on');

avgLine     = plot(waveAx, NaN, NaN, 'LineWidth', 1.8);   % primary line
avgLine_neg = plot(waveAx, NaN, NaN, 'LineWidth', 1.4);   % negative polarity line

% Noise panel
noisePanel = uipanel(leftGrid, ...
    'BorderType',      'line', ...
    'Title',           'Noise floor', ...
    'BackgroundColor', 'w');
noisePanel.Layout.Row    = 2;
noisePanel.Layout.Column = 2;

noiseGrid = uigridlayout(noisePanel, [1 4]);
noiseGrid.ColumnWidth     = {110, 90, 110, '1x'};
noiseGrid.Padding         = [10 4 10 4];
noiseGrid.ColumnSpacing   = 20;
noiseGrid.BackgroundColor = 'w';

noiseLbl = uilabel(noiseGrid, ...
    'Text',       '— µV', ...
    'FontSize',   20, ...
    'FontWeight', 'bold');
noiseLbl.Layout.Row    = 1;
noiseLbl.Layout.Column = 1;

gui_makeNoiseChip(noiseGrid, 'Rejected',        '0',   2);
gui_makeNoiseChip(noiseGrid, 'Threshold (µV)',  '—',   3);
gui_makeNoiseChip(noiseGrid, 'Artifact reject', 'Off', 4);

% Visualization Parameters
vizPanel = uipanel(leftGrid, ...
    'BorderType',      'line', ...
    'Title',           'Visualization Parameters', ...
    'BackgroundColor', 'w');
vizPanel.Layout.Row    = 2;
vizPanel.Layout.Column = 1;

vizGrid = uigridlayout(vizPanel, [2 2]);
vizGrid.ColumnWidth     = {'1x', '1x'};
vizGrid.RowHeight       = {'1x', '1x'};
vizGrid.Padding         = [10 4 10 4];
vizGrid.ColumnSpacing   = 50;
vizGrid.BackgroundColor = 'w';

% TODO: wire viz panel fields to update display
viz_startField    = gui_makeField(vizGrid, 'Start (ms)',       1, 1, 'edit', num2str(params.viz_window_ms(1)));
viz_endField      = gui_makeField(vizGrid, 'End (ms)',         1, 2, 'edit', num2str(params.viz_window_ms(2)));
viz_scaleField    = gui_makeField(vizGrid, 'Y scale (µV)',     2, 1, 'edit', num2str(params.amplitude_window_uV(2)));
viz_polarityDrop  = gui_makeField(vizGrid, 'Polarity display', 2, 2, 'drop', {'Combined', 'Separated', 'Positive only', 'Negative only'});

viz_startField.ValueChangedFcn   = @(~,~) updateVizWindow();
viz_endField.ValueChangedFcn     = @(~,~) updateVizWindow();
viz_scaleField.ValueChangedFcn   = @(~,~) updateVizScale();
viz_polarityDrop.ValueChangedFcn = @(~,~) updateVizPolarity();

%% --- Right col: previous waveforms ---

prevPanel = uipanel(plotGrid, ...
    'BorderType',      'line', ...
    'Title',           'Previous', ...
    'BackgroundColor', 'w');
prevPanel.Layout.Row    = 1;
prevPanel.Layout.Column = 2;

prevGrid = uigridlayout(prevPanel, [1 1]);
prevGrid.Padding         = [4 4 4 4];
prevGrid.BackgroundColor = 'w';

prevAx = uiaxes(prevGrid, ...
    'XTick',  [], ...
    'YTick',  [], ...
    'Box',    'on', ...
    'XLim',   params.viz_window_ms);
prevAx.Layout.Row    = 1;
prevAx.Layout.Column = 1;
xlabel(prevAx, 'Time (ms)');

%% ================================================================
%  CALLBACKS
%% ================================================================

    function onRun()
        params = readParamsFromGui();
        err    = efr_validate_params(params);
        if ~isempty(err)
            uialert(fig, err, 'Invalid parameters');
            return
        end

        state.running  = true;
        state.stop_req = false;
        setRunning(true);

        % Build callbacks
        callbacks.update_status   = @(msg)           updateStatus(msg);
        callbacks.update_waveform = @(t, avg_combined, avg_pos, avg_neg) ...
            updateWaveform(t, avg_combined, avg_pos, avg_neg);        callbacks.update_noise    = @(rms)           updateNoise(rms);
        callbacks.add_prev = @(t, avg, lv, f) addPrevWaveform(t, avg, lv, f);
        callbacks.should_stop     = @()              state.stop_req;
        callbacks.update_title = @(msg) setWaveTitle(msg);


        try
            metadata = efr_run(params, save_dir, metadata, tdt, transducer_cal, callbacks);
        catch e
            if ~isempty(tdt)
                tdt_close(tdt);
            end
            state.running = false;
            setRunning(false);
            wavePanel.Title = 'Running average';
            uialert(fig, e.message, 'Acquisition error');
            return
        end

        state.running = false;
        setRunning(false);
        wavePanel.Title = 'Running average';
        updateStatus(sprintf('Done. Total runs this session: %d', ...
            metadata.total_runs));
    end
    function onStop()
        state.stop_req = true;
        updateStatus('Stopping after this rep...');
    end

    function onEarCal()
        uialert(fig, 'Ear cal not yet implemented.', 'Coming soon');
    end

    function onCloseRequest()
        sel = uiconfirm(fig, ...
            'End this session and close EFR?', ...
            'Quit EFR', ...
            'Options',       {'Quit', 'Cancel'}, ...
            'DefaultOption', 2, ...
            'CancelOption',  2);
        if strcmp(sel, 'Quit')
            delete(fig);
            if ~isempty(tdt)
                tdt_close(tdt);
            end
        end
    end

%% ================================================================
%  NESTED HELPERS
%% ================================================================

    function p = readParamsFromGui()
        p = project_load_defaults('efr', metadata.project);
        p.stim_type    = lower(strrep(stimTypeDrop.Value, ' ', ''));
        p.stimFile = lower(stimFile.Value); 
        p.ear          = lower(earDrop.Value);
        p.polarity     = lower(polarityDrop.Value);
        p.levels_dbspl = str2num(levelsField.Value); %#ok<ST2NM>
        p.n_reps       = round(str2double(repsField.Value));
        p.mod_freq_hz  = str2num(modFreqField.Value); 
        p.mod_depth_pct = str2num(depthField.Value); %#ok<ST2NM>
        p.duty_cycle_pct = str2num(dutyField.Value); %#ok<ST2NM>
        p.carrier_freq_hz = str2num(carrField.Value); 
        p.rise_fall_ms = str2num(riseField.Value); %#ok<ST2NM>

        switch earCalDrop.Value
            case 'None'
                p.apply_ear_cal = false;
            case 'File...'
                [f, pth] = uigetfile('*.mat', 'Select ear cal file');
                if isequal(f, 0)
                    p.apply_ear_cal = false;
                else
                    p.apply_ear_cal = true;
                    p.ear_cal_file  = fullfile(pth, f);
                end
            otherwise
                p.apply_ear_cal = true;
                p.ear_cal_file  = '';
        end
    end

    function updateStatus(msg)
        statusBar.Text = msg;
    end

    function updateNoise(rms_uv)
        noiseLbl.Text = sprintf('%.2f µV', rms_uv);
    end

    function setWaveTitle(msg)
        wavePanel.Title = msg;
    end

    function setRunning(tf)
        if tf
            runBtn.Enable       = 'off';
            stopBtn.Enable      = 'on';
            statusLbl.Text      = '● Running';
            statusLbl.FontColor = [0.11 0.62 0.46];
        else
            runBtn.Enable       = 'on';
            stopBtn.Enable      = 'off';
            statusLbl.Text      = '● Idle';
            statusLbl.FontColor = [0.5 0.5 0.5];
        end
    end

    function addPrevWaveform(t, avg_uv, level_dbspl, freq_hz)
        n = length(prevAxes) + 1;
        prevAxes{n} = struct('t', t, 'avg', avg_uv, ...
            'level', level_dbspl, 'freq', freq_hz);

        cla(prevAx);
        hold(prevAx, 'on');
        for i = 1:n
            offset = (n - i) * 6;
            x_offset = length(t)-floor((length(t)/4));
            plot(prevAx, prevAxes{i}.t, prevAxes{i}.avg + offset, ...
                'Color', [0.22 0.54 0.85], 'LineWidth', 1);
            text(prevAx, t(x_offset) + 0.2, offset+.5, ...
                sprintf('%d dB', prevAxes{i}.level), ...
                'FontSize', 10, 'Color', [0.4 0.4 0.4]);
        end
        hold(prevAx, 'off');
        prevAx.YTick = [];
        prevAx.XLim  = [t(1) t(end)];
        drawnow;
    end

    function updateWaveform(t, avg_combined, avg_pos, avg_neg)

        % Baseline correct each
        avg_combined = baselineCorrect(avg_combined, t);
        avg_pos      = baselineCorrect(avg_pos, t);
        avg_neg      = baselineCorrect(avg_neg, t);

        % Pick which average to display based on polarity dropdown
        switch viz_polarityDrop.Value
            case 'Combined'
                set(avgLine, ...
                    'XData', t, 'YData', avg_combined, ...
                    'Color', colors.combined);
                set(avgLine_neg, 'XData', NaN, 'YData', NaN);
            case 'Separated'
                set(avgLine, ...
                    'XData', t, 'YData', avg_pos, ...
                    'Color', colors.positive);
                set(avgLine_neg, ...
                    'XData', t, 'YData', avg_neg, ...
                    'Color', colors.negative);
            case 'Positive only'
                set(avgLine, ...
                    'XData', t, 'YData', avg_pos, ...
                    'Color', colors.positive);
                set(avgLine_neg, 'XData', NaN, 'YData', NaN);

            case 'Negative only'
                set(avgLine, ...
                    'XData', t, 'YData', avg_neg, ...
                    'Color', colors.negative);
                set(avgLine_neg, 'XData', NaN, 'YData', NaN);
        end

    end
    function updateVizWindow()
        start_ms = str2double(viz_startField.Value);
        end_ms   = str2double(viz_endField.Value);
        if ~isnan(start_ms) && ~isnan(end_ms) && end_ms > start_ms
            waveAx.XLim = [start_ms end_ms];
            prevAx.XLim = [start_ms end_ms];
        end
    end

    function updateVizScale()
        scale = str2double(viz_scaleField.Value);
        if ~isnan(scale) && scale > 0
            waveAx.YLim = [-scale scale];
        end
    end

    function updateVizPolarity()
        % Nothing to do immediately — next update_waveform call
        % will pick up the new polarity selection automatically
    end

end   % efr_gui

%% Local Functions
function item = calTypeItem(cal_type)
% Dropdown entry for a cal_type from the params.
switch lower(cal_type)
    case 'fpl';     item = 'FPL';
    case 'spl';     item = 'SPL';
    case 'none';    item = 'None';
    case 'allstop'; item = 'Allstop';
    otherwise;      item = 'Atten';
end
end
