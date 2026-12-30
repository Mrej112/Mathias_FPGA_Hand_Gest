% analyze_dataset_spectrum.m  -  where is the gesture energy?
% Justifies the filter band edges (passband 6 Hz, stopband 12 Hz) from the dataset.
% Press Run. Needs dataset.mat in the same folder (converted from dataset.npz).
%
% Method, for every window (310 samples = 2.98 s) and every axis:
%   remove the mean (gravity / offset) -> Hann window -> FFT -> power spectrum.
%   Frequency resolution 104/310 = 0.34 Hz, 0 ... 52 Hz.
%
% IMPORTANT - this dataset was recorded THROUGH the IIR filter:
%   * Above ~6 Hz the filter itself removed the content (-41 dB from 12 Hz). This data
%     therefore CANNOT show how much noise/tremor there was above 6 Hz - use raw
%     recordings for that (the viewer's Record button saves raw + FIR + IIR).
%   * Inside the passband 0-6 Hz the IIR changes the signal by at most 0.45 dB, so the
%     distribution of energy INSIDE 0-6 Hz is still valid. Checked on recordings that
%     have raw and IIR of the same gestures: 90.1 % (raw) vs 90.3 % (IIR) of the
%     0-6 Hz energy lies below 3 Hz; 95 % lies below 2.7 Hz in both.
%   -> All percentages here are "share of the 0-6 Hz energy".
%
% Output (folder "figures" next to this script, PNG 300 dpi + PDF):
%   spectrum_per_class   mean power spectrum per class, accelerometer and gyroscope,
%                        pass/transition/stop band shaded, IIR response on the right axis
%   cumulative_energy    cumulative share of the 0-6 Hz energy vs frequency, 90/95 % lines
%   f95_per_window       per window: frequency below which 95 % of its 0-6 Hz energy lies
%   spectrum_table.csv   the numbers printed in the Command Window

here = fileparts(mfilename('fullpath'));
if isempty(here), here = pwd; end
S  = load(fullfile(here, 'dataset.mat'));
X  = double(S.X);                       % N x 310 x 6 : ax ay az gx gy gz
y  = string(S.y(:));
fs = double(S.fs);
[N, n, ~] = size(X);
classes = ["circle", "square", "triangle", "line", "idle"];
classes = classes(ismember(classes, unique(y)));
K = numel(classes);
outDir = fullfile(here, 'figures');
if ~isfolder(outDir), mkdir(outDir); end

% physical units (only the absolute PSD in figure 1 depends on this)
scale = [S.acc_lsb_g * [1 1 1], S.gyro_lsb_dps * [1 1 1]];
X = X .* reshape(scale, 1, 1, 6);

SEN = struct('name', {'Accelerometer', 'Gyroscope'}, 'ch', {1:3, 4:6}, ...
             'unit', {'g^2/Hz', '(°/s)^2/Hz'});
COL = [0.85 0.20 0.20; 0.15 0.40 0.85; 0.20 0.60 0.25; 0.80 0.45 0.05; 0.45 0.45 0.45];

% ---------------- power spectra (no toolbox needed) ----------------
w  = 0.5 - 0.5 * cos(2 * pi * (0:n-1)' / (n - 1));          % Hann window
Xd = X - mean(X, 2);                                         % remove gravity / offset
F  = fft(Xd .* reshape(w, 1, n), [], 2);
nf = floor(n / 2) + 1;
P  = abs(F(:, 1:nf, :)).^2 / (fs * sum(w.^2));               % PSD, unit^2/Hz
P(:, 2:end-1, :) = 2 * P(:, 2:end-1, :);                     % one-sided (n even: last bin = Nyquist)
f  = (0:nf-1)' * fs / n;
inband = f > 0 & f <= 6;

% mean spectrum per class and sensor (over windows and the 3 axes of the sensor)
Pc = zeros(nf, K, 2);
for s = 1:2
    for k = 1:K
        q = mean(P(y == classes(k), :, SEN(s).ch), 1);       % 1 x nf x 3
        Pc(:, k, s) = reshape(mean(q, 3), [], 1);
    end
end

% ---------------- numbers ----------------
idleTot = [NaN NaN];
ki = find(classes == "idle");
if ~isempty(ki)
    for s = 1:2, idleTot(s) = sum(Pc(inband, ki, s)); end
end
rows = cell(0, 9);
for s = 1:2
    for k = 1:K
        p   = Pc(:, k, s);
        tot = sum(p(inband));
        cum = cumsum(p .* inband) / tot;
        sh  = @(lim) 100 * sum(p(f > 0 & f <= lim)) / tot;
        rows(end+1, :) = {char(classes(k)), SEN(s).name, sh(1), sh(2), sh(3), sh(4), ...
                          f(find(cum >= 0.90, 1)), f(find(cum >= 0.95, 1)), ...
                          10 * log10(tot / idleTot(s))}; %#ok<SAGROW>
    end
end
T = cell2table(rows, 'VariableNames', {'class', 'sensor', 'below_1Hz_pct', 'below_2Hz_pct', ...
    'below_3Hz_pct', 'below_4Hz_pct', 'f90_Hz', 'f95_Hz', 'power_vs_idle_dB'});
writetable(T, fullfile(outDir, 'spectrum_table.csv'));

fprintf('\nShare of the 0-6 Hz energy (mean spectrum of each class, %d windows):\n', N);
fprintf('%-9s %-13s %6s %6s %6s %6s %7s %7s %10s\n', 'class', 'sensor', '<1Hz', '<2Hz', '<3Hz', '<4Hz', ...
        'f90', 'f95', 'vs idle');
for i = 1:height(T)
    fprintf('%-9s %-13s %5.1f%% %5.1f%% %5.1f%% %5.1f%% %5.2f Hz %5.2f Hz %+7.1f dB\n', T.class{i}, T.sensor{i}, ...
        T.below_1Hz_pct(i), T.below_2Hz_pct(i), T.below_3Hz_pct(i), T.below_4Hz_pct(i), ...
        T.f90_Hz(i), T.f95_Hz(i), T.power_vs_idle_dB(i));
end
fprintf('f90 / f95 = frequency below which 90 %% / 95 %% of the 0-6 Hz energy lies.\n');
fprintf('vs idle  = 0-6 Hz power of the class relative to the idle class (how far above the noise floor).\n');

% ---------------- IIR response (from the deployed fixed-point coefficients) ----------------
sos = [  501   -806   501  -29022  14808;          % b0 b1 b2 (s16,15)  a1 a2 (s16,14)
       25333 -14962 25333  -27203  11668];
fi = linspace(0.01, fs / 2, 2000)';
z  = exp(1i * 2 * pi * fi / fs);
H  = ones(size(z));
for r = 1:size(sos, 1)
    b = sos(r, 1:3) / 2^15;  a = [1, sos(r, 4:5) / 2^14];
    H = H .* (b(1) + b(2) ./ z + b(3) ./ z.^2) ./ (a(1) + a(2) ./ z + a(3) ./ z.^2);
end
Hdb = 20 * log10(abs(H));

% ---------------- figure 1: spectrum per class ----------------
fig = figure('Color', 'w', 'Units', 'centimeters', 'Position', [2 2 18 17]);
tl = tiledlayout(fig, 2, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
for s = 1:2
    h = nexttile(tl); hold(h, 'on');
    xregion(h, 0, 6,       'FaceColor', [0.20 0.70 0.30], 'FaceAlpha', 0.10, 'HandleVisibility', 'off');
    xregion(h, 6, 12,      'FaceColor', [0.95 0.75 0.10], 'FaceAlpha', 0.15, 'HandleVisibility', 'off');
    xregion(h, 12, fs / 2, 'FaceColor', [0.50 0.50 0.50], 'FaceAlpha', 0.10, 'HandleVisibility', 'off');
    for k = 1:K
        plot(h, f, 10 * log10(Pc(:, k, s)), 'Color', COL(k, :), 'LineWidth', 1.4, ...
             'DisplayName', classes(k));
    end
    ylabel(h, ['PSD (dB re 1 ' SEN(s).unit ')']);
    title(h, sprintf('%s: mean power spectrum per class (IIR-filtered data)', SEN(s).name));
    yyaxis(h, 'right');
    plot(h, fi, Hdb, 'k--', 'LineWidth', 1.1, 'DisplayName', 'IIR gain (right axis)');
    ylabel(h, 'IIR gain (dB)'); ylim(h, [-70 10]);
    h.YAxis(2).Color = 'k';
    yyaxis(h, 'left'); h.YAxis(1).Color = 'k';
    xlim(h, [0 fs / 2]); grid(h, 'on'); box(h, 'on');
    yl = ylim(h);
    text(h, 3, yl(2), 'passband', 'HorizontalAlignment', 'center', 'VerticalAlignment', 'top', 'FontWeight', 'bold');
    text(h, 9, yl(2), 'transition', 'HorizontalAlignment', 'center', 'VerticalAlignment', 'top', 'FontWeight', 'bold');
    text(h, 32, yl(2), 'stopband (content removed by the IIR itself)', 'HorizontalAlignment', 'center', ...
         'VerticalAlignment', 'top', 'FontWeight', 'bold');
    if s == 2, xlabel(h, 'Frequency (Hz)'); end
    legend(h, 'Location', 'east');
end
save_fig(fig, fullfile(outDir, 'spectrum_per_class'));

% ---------------- figure 2: cumulative energy inside 0-6 Hz ----------------
fig = figure('Color', 'w', 'Units', 'centimeters', 'Position', [2 2 18 8]);
tl = tiledlayout(fig, 1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
for s = 1:2
    h = nexttile(tl); hold(h, 'on');
    for k = 1:K
        p = Pc(:, k, s); cum = 100 * cumsum(p .* inband) / sum(p(inband));
        plot(h, f(inband), cum(inband), '-', 'Color', COL(k, :), 'LineWidth', 1.6, 'DisplayName', classes(k));
        i95 = find(cum >= 95, 1);
        plot(h, f(i95), cum(i95), 'o', 'MarkerFaceColor', COL(k, :), 'MarkerEdgeColor', 'k', ...
             'HandleVisibility', 'off');
    end
    yline(h, 90, ':', '90 %', 'HandleVisibility', 'off', 'LabelHorizontalAlignment', 'left');
    yline(h, 95, ':', '95 %', 'HandleVisibility', 'off', 'LabelHorizontalAlignment', 'left');
    xlim(h, [0 6]); ylim(h, [0 100]); grid(h, 'on'); box(h, 'on');
    xlabel(h, 'Frequency (Hz)');
    if s == 1, ylabel(h, 'Cumulative share of 0-6 Hz energy (%)'); end
    title(h, SEN(s).name);
    legend(h, 'Location', 'southeast');
end
title(tl, 'Where the gesture energy lies inside the 6 Hz passband (dots = 95 %)');
save_fig(fig, fullfile(outDir, 'cumulative_energy'));

% ---------------- figure 3: per window ----------------
f95w = zeros(N, 2);
for s = 1:2
    q = squeeze(mean(P(:, :, SEN(s).ch), 3));                % N x nf
    for i = 1:N
        cum = cumsum(q(i, :)' .* inband) / sum(q(i, inband));
        f95w(i, s) = f(find(cum >= 0.95, 1));
    end
end
cls  = categorical([y; y], classes);
sens = categorical([repmat("Accelerometer", N, 1); repmat("Gyroscope", N, 1)]);
fig = figure('Color', 'w', 'Units', 'centimeters', 'Position', [2 2 18 8]);
h = axes(fig); hold(h, 'on');
boxchart(h, cls, [f95w(:, 1); f95w(:, 2)], 'GroupByColor', sens);
yline(h, 6, '--', 'passband edge 6 Hz', 'Color', [0.1 0.5 0.2], 'LineWidth', 1.2, ...
      'HandleVisibility', 'off', 'LabelHorizontalAlignment', 'left');
ylim(h, [0 6.5]); grid(h, 'on'); box(h, 'on');
ylabel(h, 'f_{95} per window (Hz)');
title(h, 'Per window: frequency below which 95 % of its 0-6 Hz energy lies');
legend(h, 'Location', 'southwest');
save_fig(fig, fullfile(outDir, 'f95_per_window'));

fprintf('\nPer window f95 (median / 90th percentile / max), accelerometer | gyroscope:\n');
for k = 1:K
    m = y == classes(k);
    a = sort(f95w(m, 1)); g = sort(f95w(m, 2));
    p90 = @(v) v(max(1, ceil(0.9 * numel(v))));
    fprintf('  %-9s %4.2f / %4.2f / %4.2f Hz  |  %4.2f / %4.2f / %4.2f Hz\n', classes(k), ...
            median(a), p90(a), max(a), median(g), p90(g), max(g));
end
fprintf('\nFigures and table saved in %s\n', outDir);
winopen(outDir);

% =====================================================================
function save_fig(fig, base)
exportgraphics(fig, [base '.png'], 'Resolution', 300);
exportgraphics(fig, [base '.pdf'], 'ContentType', 'vector');
end
