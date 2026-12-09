function fig = ww_force_light(fig)
% WW_FORCE_LIGHT  Force a figure to use the light theme.
%
%   fig = ww_force_light(fig)
%
% MATLAB R2025a added dark mode; figures follow the user's MATLAB
% appearance setting unless told otherwise. Where's Whaledo's label colors
% are chosen for a white background, so call this right after creating a
% figure or uifigure to keep it light regardless of that setting.
%
% Older releases have no Theme property (figures are always light), so
% this does nothing there. Accepts a single handle or an array of handles.

for k = 1:numel(fig)
    if isgraphics(fig(k)) && isprop(fig(k), 'Theme')
        fig(k).Theme = 'light';
    end
end

end
