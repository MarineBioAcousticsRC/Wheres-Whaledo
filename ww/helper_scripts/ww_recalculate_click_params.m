% ww_recalculate_click_params
%
% LMB 12/04/2026
% Recalculates click spectra (Spectra), peak frequency (PeakFr), and
% peak-to-peak received level (ppRL) in Where's Whaledo detector output,
% using the current ww_calculate_click_params.
%
% Why: before the 12/2026 fix, ww_calculate_click_params looked the
% transfer function up at multiples of the GUI bin width (default 1000 Hz)
% while the FFT bins were 500 Hz apart, so each bin was corrected with the
% TF from ~2x its true frequency. Spectra, PeakFr, and ppRL were all
% affected. Detection times, DOA, TDOA, labels, etc. were not.
%
% For each detection in each file, this script re-reads the xwav data
% around the saved detection time, filters it with the same filter as the
% detector, pulls out the click the same way the detector does, and calls
% ww_calculate_click_params. Only the Spectra, PeakFr, and ppRL columns and
% the freq vectors are replaced; everything else in the file (including
% labels/species in cleaned files) is kept. Works on raw detector output
% and on cleaned *_DET.mat files.
%
% Uses: ww_build_xwav_dir, ww_subset_xwav_dir, ww_read_xwav,
%       ww_calculate_click_params (all need to be on your path)

clearvars

% ---- settings ----
detFolder = 'H:\FKW\Tracking\HGC_Tracking\Lanai_HGC_LMB\cleaned_encounters'; % folder with detection files
fileFilter = '*_DET.mat'; % which files to process: '*.mat' for raw detector output, '*_DET.mat' for cleaned files
searchSubfolders = true; % true: also look in subfolders of detFolder (e.g. cleaned_encounters\encXX\)
overwriteFiles = true; % true: overwrite the original files in place (outFolder is ignored); false: save corrected copies to outFolder
outFolder = 'H:\FKW\Tracking\HGC_Tracking\Lanai_HGC_LMB\cleaned_encounters_recalc'; % used when overwriteFiles = false; keeps the same subfolder structure and file names
binWidth_hz = []; % spectra bin width (Hz); [] = use the bin width saved with each file (p{j}.binWidth_hz)
xwavPathOverride = struct(); % if xwavs have moved since detection, give new paths per instrument
xwavPathOverride.LANAI_A_01_E = 'D:\'; % E array disks (LANAI_A_01_E_C4_disk01-03)
xwavPathOverride.LANAI_A_01_W = 'E:\'; % W array disks (LANAI_A_01_W_C4_disk01-03)
configFile = 'H:\FKW\Tracking\HGC_Tracking\Lanai_HGC_LMB\config\Lanai_HGC_LMB_metadata.mat'; % project config file; instrument order (which DET{j} is which instrument) is taken from it the same way the detector does
useParallel = false; % true: process files in parallel (parfor)

% ---- find files ----
if searchSubfolders
    files = dir(fullfile(detFolder,'**',fileFilter));
else
    files = dir(fullfile(detFolder,fileFilter));
end
fprintf('Found %d files matching %s in %s\n', numel(files), fileFilter, detFolder);

% instrument order from the project config: same rule as ww_run_detect_localize
% (instrument_orientation\*_harp4chParams.mat files, in dir order)
cfg = load(configFile, 'project');
projectFolder = extractBefore(string(configFile), cfg.project.ConfigRelFilePath);
paramsFiles = dir(projectFolder + cfg.project.InstrumentOrientationRelPath + "\*harp4chParams.mat");
if isempty(paramsFiles)
    error('No *harp4chParams.mat files found in %s', projectFolder + cfg.project.InstrumentOrientationRelPath);
end
instrumentOrder = extractBefore(string({paramsFiles.name}), '_harp4chParams.mat');
fprintf('Instrument order from project config: %s\n', strjoin("DET{" + (1:numel(instrumentOrder)) + "} = " + instrumentOrder, ', '));

opts.binWidth_hz = binWidth_hz;
opts.xwavPathOverride = xwavPathOverride;
opts.instrumentOrder = instrumentOrder;

outFiles = strings(numel(files),1);
baseFolder = regexprep(strrep(char(detFolder),'/',filesep), '[\\/]+$', ''); % normalize slashes, drop trailing one
for fi = 1:numel(files)
    if overwriteFiles
        outFiles(fi) = fullfile(files(fi).folder, files(fi).name); % save over the original
    else
        thisFolder = strrep(files(fi).folder,'/',filesep);
        relFolder = thisFolder(numel(baseFolder)+1:end); % keep subfolder structure
        outFiles(fi) = fullfile(outFolder, relFolder, files(fi).name);
    end
end
if overwriteFiles
    fprintf('overwriteFiles = true: original files will be replaced.\n');
end

% ---- process ----
if useParallel
    parfor fi = 1:numel(files)
        recalc_file(fullfile(files(fi).folder,files(fi).name), outFiles(fi), opts);
    end
else
    for fi = 1:numel(files)
        fprintf('(%d/%d) ', fi, numel(files));
        recalc_file(fullfile(files(fi).folder,files(fi).name), outFiles(fi), opts);
    end
end
if overwriteFiles
    fprintf('Done. Original files were overwritten in %s\n', detFolder);
else
    fprintf('Done. Corrected files are in %s\n', outFolder);
end


% ---- local functions ----
function recalc_file(inFile, outFile, opts)

global PARAMS
PARAMS.conversion.spd = 86400; % needed by ww_subset_xwav_dir (also set on parallel workers)

[~, fname, fext] = fileparts(inFile);
S = load(inFile);
if ~all(isfield(S, {'DET','freq','p'}))
    fprintf('%s: no DET/freq/p, skipping\n', fname); return
end

recalcInfo = struct('date', datetime('now'), 'sourceFile', string(inFile), ...
    'instrument', strings(1,numel(S.DET)), 'binWidth_hz', nan(1,numel(S.DET)), ...
    'nDets', zeros(1,numel(S.DET)), 'nNotFound', zeros(1,numel(S.DET)));

for j = 1:numel(S.DET)
    T = S.DET{j};
    if isempty(T) || height(T) == 0, continue, end
    detParam = S.p{j};

    % which instrument this DET{j} is (from the project config)
    if j > numel(opts.instrumentOrder)
        error('%s: DET has %d instruments but the project config lists %d.', fname, numel(S.DET), numel(opts.instrumentOrder));
    end
    inst = opts.instrumentOrder(j);

    % older (v2.0) files: TF, channel and bin width are saved at the top of
    % p{j} instead of per instrument; put them where ww_calculate_click_params expects them
    if ~isfield(detParam, inst) || ~isstruct(detParam.(inst))
        detParam.(inst) = struct('xwavPath', '', 'TFpath', detParam.tfFullFile, 'channel', detParam.channel);
    end
    if ~isfield(detParam, 'binWidth_hz') && isfield(detParam, 'binWidth_Hz')
        detParam.binWidth_hz = detParam.binWidth_Hz;
    end
    if ~isfield(detParam, 'twin')
        detParam.twin = 15; % detector default read length (s)
    end

    if isfield(opts.xwavPathOverride, inst)
        detParam.(inst).xwavPath = opts.xwavPathOverride.(inst);
    end
    if isempty(detParam.(inst).xwavPath)
        error('%s: no xwav path saved for %s; set xwavPathOverride.%s at the top of the script.', fname, inst, inst);
    end
    if ~isempty(opts.binWidth_hz)
        detParam.binWidth_hz = opts.binWidth_hz;
    end

    % xwavs covering this file's detections
    XH = ww_build_xwav_dir(detParam.(inst).xwavPath);
    if isempty(XH)
        error('%s: no xwavs found in %s for %s; set xwavPathOverride.', fname, detParam.(inst).xwavPath, inst);
    end
    tDet = datenum(T.TDet); % same (year-2000) datenum convention as the xwav headers
    padDays = 1/86400;
    [XHsub, ~, ~, rfTimes, rfSamples, fs] = ww_subset_xwav_dir(XH, min(tDet)-padDays, max(tDet)+padDays);
    if isempty(XHsub)
        error('%s: no xwav data in %s during these detections (%s).', fname, detParam.(inst).xwavPath, inst);
    end

    % same filter as ww_run_detect_localize
    if detParam.bpEdges(2) == fs/2
        [b, a] = ellip(4,0.1,40,detParam.bpEdges(1)*2/fs,'high');
    else
        [b, a] = ellip(4,0.1,40,detParam.bpEdges.*2/fs);
    end
    ch = detParam.(inst).channel;
    buff = (detParam.bufferLength_ms/1E3)*fs; % samples either side of the peak, as in the detector
    padSamp = round(0.05*fs); % 50 ms of extra data either side of each read, for filter settling
    maxChunk = round(detParam.twin*fs); % read at most this many samples at a time

    % sample index of each detection within its xwav
    xwavIdx = nan(height(T),1);
    detSamp = nan(height(T),1);
    for xv = 1:numel(XHsub)
        rf = rfTimes{xv};
        cumS = [0 cumsum(rfSamples{xv})];
        for r = 1:size(rf,1)
            inRf = tDet >= rf(r,1) & tDet <= rf(r,2) & isnan(xwavIdx);
            xwavIdx(inRf) = xv;
            detSamp(inRf) = cumS(r) + round((tDet(inRf) - rf(r,1))*86400*fs);
        end
    end

    nRows = height(T);
    newSpec = nan(nRows, 0); newPk = nan(nRows,1); newPP = nan(nRows,1);
    f = [];
    found = false(nRows,1);

    for xv = unique(xwavIdx(~isnan(xwavIdx)))'
        fileXwav = fullfile(XHsub(xv).folder, XHsub(xv).name);
        nSampXwav = sum(rfSamples{xv});
        rows = find(xwavIdx == xv);
        [~, o] = sort(detSamp(rows)); rows = rows(o);

        k = 1;
        while k <= numel(rows)
            % group detections into one read of up to maxChunk samples
            kEnd = k;
            while kEnd < numel(rows) && detSamp(rows(kEnd+1)) - detSamp(rows(k)) < maxChunk
                kEnd = kEnd + 1;
            end
            these = rows(k:kEnd);
            s = max(1, detSamp(these(1)) - padSamp);
            e = min(nSampXwav, detSamp(these(end)) + padSamp);
            [x, t, ~] = ww_read_xwav(fileXwav, [s e], rfTimes{xv}, rfSamples{xv});
            xf = filtfilt(b, a, x);
            tdn = datenum(t);

            for r = these'
                % locate the detection by its saved time, then snap to the
                % filtered peak (the detector picked peaks on this channel)
                [dt, i0] = min(abs(tdn - tDet(r)));
                if dt*86400 > 2/fs, continue, end
                win = max(1,i0-2):min(size(xf,1),i0+2);
                [~, im] = max(xf(win,ch));
                ind = win(im);

                cStart = max(1, ind - buff);
                cEnd = min(size(xf,1), ind + buff);
                clickBuff = xf(cStart:cEnd, ch)';

                [specClickTf, peakFr, ppSignal, f] = ww_calculate_click_params(clickBuff, fs, inst, detParam);
                if isempty(newSpec) % first click: spectra length is now known
                    newSpec = nan(nRows, numel(specClickTf));
                end
                newSpec(r,:) = specClickTf;
                newPk(r) = peakFr;
                newPP(r) = ppSignal;
                found(r) = true;
            end
            k = kEnd + 1;
        end
    end

    if ~any(found)
        warning('%s [%s]: none of the detections were found in the xwavs; left unchanged.', fname, inst);
        continue
    end
    if ~all(found)
        warning('%s [%s]: %d of %d detections not found in the xwavs; their Spectra/PeakFr/ppRL are NaN.', ...
            fname, inst, sum(~found), nRows);
    end

    dPP = newPP - T.ppRL;
    T.Spectra = newSpec;
    T.PeakFr = newPk;
    T.ppRL = newPP;
    S.DET{j} = T;
    S.freq{j} = f;
    S.p{j}.binWidth_hz = detParam.binWidth_hz;

    recalcInfo.instrument(j) = inst;
    recalcInfo.binWidth_hz(j) = detParam.binWidth_hz;
    recalcInfo.nDets(j) = nRows;
    recalcInfo.nNotFound(j) = sum(~found);
    fprintf('%s [%s]: %d dets recalculated, median ppRL change %+.1f dB\n', ...
        fname, inst, sum(found), median(dPP, 'omitnan'));
end

S.recalcInfo = recalcInfo;
outDir = fileparts(outFile);
if ~isfolder(outDir), mkdir(outDir); end
save(outFile, '-struct', 'S');

end
