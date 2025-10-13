function guiAcousticViewer(data, dataFiltGrid, lowFreq, highFreq, numFreq)

% guiAcousticViewer_local - Interactive GUI to explore filtered acoustic signals
%
% Written by GPT-4o // Prompter: Tristan Liardon
%
% This function launches an interactive graphical interface for visualizing
% raw and bandpass-filtered acoustic signals. It allows the user to explore
% signals based on selected source and receiver pairs, and to sweep through
% different frequency filter bands and time windows. Useful for assessing 
% the effect of different bandpass ranges on signal quality.
%
% INPUTS:
%   data         - Raw acoustic signals [sequence, time, source, receiver]
%   dataFiltGrid - Cell array of filtered signals from `gridFilter` 
%                  (size: numFreq x numFreq)
%   lowFreq      - 2-element vector [lowMin, lowMax] defining lower bandpass bounds (Hz)
%   highFreq     - 2-element vector [highMin, highMax] defining upper bandpass bounds (Hz)
%   numFreq      - Number of frequency steps for both low and high cutoffs
%
% Notes:
%   - The GUI provides sliders for selecting bandpass frequency indices and 
%     numeric fields to specify time window start and end indices.
%   - The source and receiver can be selected via interactive tables.
%   - A real-time plot shows the raw and filtered signal overlays.
%   - Invalid (low >= high) frequency combinations are disabled in plotting.

%% Generate frequency vectors
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

%% Setup
[nSeq, nTime, nSrc, nRcv] = size(data);

% Default values
iseq = 1;
tStart = 1;
tEnd = nTime;

%% Create GUI components
f = uifigure('Name', 'Acoustic Signal Viewer', 'Position', [100 100 1000 600]);

% Source table
uitSrc = uitable(f, 'Data', num2cell((0:nSrc-1)'), 'ColumnName', {"Source"}, ...
    'Position', [20 300 100 250], 'ColumnEditable', false, 'CellSelectionCallback', @updateFromTables);

% Receiver table
uitRcv = uitable(f, 'Data', num2cell((0:nRcv-1)'), 'ColumnName', {"Receiver"}, ...
    'Position', [20 30 100 250], 'ColumnEditable', false, 'CellSelectionCallback', @updateFromTables);

% Sliders for frequency bounds (simulate discrete steps)
lblLow = uilabel(f, 'Position', [150 510 100 22], 'Text', 'Low freq (Hz)');
sldLow = uislider(f, 'Position', [250 520 200 3], 'Limits', [1 numFreq], 'Value', 1);
sldLow.MajorTicks = 1:numFreq;
sldLow.MajorTickLabels = compose('%.0f', lowVals);

lblHigh = uilabel(f, 'Position', [470 510 100 22], 'Text', 'High freq (Hz)');
sldHigh = uislider(f, 'Position', [570 520 200 3], 'Limits', [1 numFreq], 'Value', numFreq);
sldHigh.MajorTicks = 1:numFreq;
sldHigh.MajorTickLabels = compose('%.0f', highVals);

% Text inputs for start and end
lblStart = uilabel(f, 'Position', [150 470 80 22], 'Text', 'Start idx');
edtStart = uieditfield(f, 'numeric', 'Position', [230 470 80 22], 'Value', tStart);

lblEnd = uilabel(f, 'Position', [330 470 80 22], 'Text', 'End idx');
edtEnd = uieditfield(f, 'numeric', 'Position', [410 470 80 22], 'Value', tEnd);

% Axes
ax = uiaxes(f, 'Position', [150 30 800 400]);
title(ax, 'Signal Comparison')
xlabel(ax, 'Sample index')
ylabel(ax, 'Amplitude')

% Selection holders
selectedSrc = 1;
selectedRcv = 1;

%% Callback to update plot
    function updatePlot()
        is = selectedSrc;
        ir = selectedRcv;

        lowIdx = round(sldLow.Value);
        highIdx = round(sldHigh.Value);

        t1 = max(1, round(edtStart.Value));
        t2 = min(nTime, round(edtEnd.Value));

        if lowVals(lowIdx) >= highVals(highIdx)
            cla(ax);
            title(ax, 'Invalid frequency range');
            return;
        end

        yRaw = squeeze(data(iseq, :, is, ir));
        yFilt = squeeze(dataFiltGrid{lowIdx, highIdx}(iseq, :, is, ir));

        plot(ax, t1:t2, yRaw(t1:t2), 'Color', [0.8 0.8 0.8]); hold(ax, 'on');
        plot(ax, t1:t2, yFilt(t1:t2), 'k'); hold(ax, 'off');
        legend(ax, {'Raw', 'Filtered'});
        title(ax, sprintf('S%d - R%d | %.0f - %.0f Hz', ...
            is-1, ir-1, lowVals(lowIdx), highVals(highIdx)))
    end

%% Callback from table selection
    function updateFromTables(src, event)
        if isempty(event.Indices)
            return;
        end
        row = event.Indices(1);
        if src == uitSrc
            selectedSrc = row;
        elseif src == uitRcv
            selectedRcv = row;
        end
        updatePlot();
    end

% Add listeners
sldLow.ValueChangedFcn = @(~,~) updatePlot();
sldHigh.ValueChangedFcn = @(~,~) updatePlot();
edtStart.ValueChangedFcn = @(~,~) updatePlot();
edtEnd.ValueChangedFcn = @(~,~) updatePlot();

% Initial plot
updatePlot();
end