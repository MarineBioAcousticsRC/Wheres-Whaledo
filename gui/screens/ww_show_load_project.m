function ww_show_load_project()

% ww_show_load_project
%
% pick an existing project folder, find metatdata.mat file, and load values
% into PARAMS.project. triggers the project workflow screen.

global PARAMS HANDLES

selFolder = uigetdir(pwd, "Select Project Folder");

HANDLES.fig.main.Visible = 'off';
HANDLES.fig.main.Visible = 'on';
drawnow;

if isequal(selFolder,0); return; end % user cancelled

% strip trailing separators so a drive root like "E:\" becomes "E:"
PARAMS.projectSaveFolder = strip(string(selFolder), "right", "\");

% look in <project>\config first; only search subfolders if that fails and
% we're not at a drive root (a recursive search there would scan the whole drive)
cfgFile = dir(PARAMS.projectSaveFolder + "\config\*_metadata.mat"); % config file
isDriveRoot = ~contains(PARAMS.projectSaveFolder, "\");
if isempty(cfgFile) && ~isDriveRoot
    cfgFile = dir(PARAMS.projectSaveFolder + "\**\config\*_metadata.mat");
end

if numel(cfgFile) == 1 % if we found one metadata file
    project = load(fullfile(cfgFile(1).folder,cfgFile(1).name)); % load config file into global PARAMS
    PARAMS.project = project.project;
    % project folder is the parent of the config folder
    PARAMS.projectSaveFolder = strip(string(fileparts(cfgFile(1).folder)), "right", "\");
    % rebuild relative paths (repairs configs saved with <missing> paths)
    PARAMS.project.ConfigRelFilePath = "\config\" + string(cfgFile(1).name);
    if isfield(PARAMS.project,'InstrumentOrientationRelPath')
        PARAMS.project.InstrumentOrientationRelPath = "\instrument_orientation";
    end
    ww_show_workflow();  % pull up the next screen

elseif isempty(cfgFile) % if we didn't find a metadata file
    uialert(HANDLES.fig.main, ...
        "Could not find a project metadata .txt file in:" + newline + ...
        "  " + PARAMS.projectSaveFolder + newline + newline + ...
        "Expected one of:" + newline + ...
        "  config\project_metadata.txt" + newline + ...
        "  config\*_metadata.txt", ...
        "Metadata file not found");
    return

elseif numel(cfgFile) > 1 % if we found multiple config files (yikes)
    uialert(HANDLES.fig.main, ...
        "Found multiple project metadata .txt files in:" + newline + ...
        "  " + PARAMS.projectSaveFolder + newline + newline + ...
        "You may only provide one config file per project.", ...
        "Multiple metadata files found");
    return
end

end