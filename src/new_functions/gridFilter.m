function dataFiltGrid = gridFilter(data, lowFreq, highFreq, numFreq, Fs, order)
% gridFilter - Apply bandpass Butterworth filtering over a frequency grid
%
% GEL - EPFL - 2025 | Tristan Liardon
%
% This function applies a zero-phase Butterworth bandpass filter to a 4D array
% of acoustic data over a 2D grid of frequency bounds. It filters each signal
% only for valid (low < high) frequency combinations, producing a cell array of
% filtered data arrays. This enables systematic analysis of frequency-band effects.
%
% INPUTS:
%   data      - 4D array [sequence, time, source, receiver] of raw acoustic data
%   lowFreq   - [lowMin, lowMax] range of lower cutoff frequencies (Hz)
%   highFreq  - [highMin, highMax] range of upper cutoff frequencies (Hz)
%   numFreq   - Number of frequency values in the grid for both low and high cutoffs
%   Fs        - Sampling frequency (Hz)
%   order     - Order of the Butterworth filter
%
% OUTPUTS:
%   dataFiltGrid - Cell array (numFreq x numFreq), each cell contains the filtered
%                  4D data array for a given bandpass frequency range
%
% Notes:
%   - Filtering is applied only when lowFreq < highFreq for a given grid cell.
%   - Filtering is done with zero-phase using symmetric padding.
%   - Invalid filter combinations are skipped and may contain zeros or empty cells.


% Set the frequencies to use
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

% Initialize the filtered signals
dataFiltGrid = cell(numFreq, numFreq);
validCombinations = false(numFreq, numFreq);

% Iterate on each frequency of the grid (numFreq x numFreq)
for i = 1:numFreq
    for j = 1:numFreq
        % Filter only if the lowpass is higher than the highpass
        if lowVals(i) < highVals(j)

            filtered = bandpassFilter(data, Fs, lowVals(i), highVals(j), order);
            dataFiltGrid{i,j} = filtered;
            validCombinations(i,j) = true;

            disp("Filter " + num2str((i-1) * numFreq + j) + " / " + num2str(numFreq^2) + " finished")

        else
            dataFiltGrid{i,j} = [];
        end
    end
end
end
