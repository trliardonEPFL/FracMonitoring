function yOut = zeroPhaseFilterPadded(b, a, x)

% zeroPhaseFilterPadded - Zero-phase Butterworth filtering with symmetric padding
%
% Written by GPT-4o // Prompter: Tristan Liardon
%
% This function applies zero-phase Butterworth filtering to a 1D signal using
% symmetric reflection padding and forward-backward filtering to avoid phase
% distortion. Padding is reflected and scaled to maintain continuity at the edges.
%
% INPUTS:
%   b, a - Butterworth filter coefficients (as returned by `butter`)
%   x    - Input signal (1D array or column vector)
%
% OUTPUTS:
%   yOut - Filtered signal, same size as input, with zero-phase distortion
%
% Notes:
%   - Padding length is 3 times the filter length (limited to signal length).
%   - Padding uses reflected values to reduce boundary artifacts.
%   - Filtering is applied forward and then backward on the flipped signal.
%   - Final output excludes the padding to match original signal length.

wasVector = isvector(x);
wasRowVector = wasVector && isrow(x);

if wasVector
    x = x(:);
end

if size(x, 1) < 2
    yOut = x;
    if wasRowVector
        yOut = yOut.';
    end
    return;
end

nPad = 3 * max(length(a), length(b));
nPad = min(nPad, size(x, 1) - 1);  % avoid over-padding

% Reflect padding along the sample dimension for all traces at once.
prePad  = 2 * x(1, :) - x((nPad + 1):-1:2, :);
postPad = 2 * x(end, :) - x((end - 1):-1:(end - nPad), :);

xPad = [prePad; x; postPad];

% Forward-backward filtering along the first dimension.
yPad = filter(b, a, xPad, [], 1);
yPad = filter(b, a, flipud(yPad), [], 1);
yOut = flipud(yPad);

% Remove padding
yOut = yOut(nPad+1:end-nPad, :);

if wasRowVector
    yOut = yOut.';
end
end
