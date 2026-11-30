function pos = ww_screen_pos(refPos)
% pos = ww_screen_pos(refPos)
%
% Scales a figure position [left bottom width height] written for a
% 1920x1080 reference screen (as in brushing_colors/brushing_pastel) to the
% screen MATLAB is currently running on, so the Brush DOA windows keep the
% same layout on smaller or larger monitors. The result is clamped so the
% window stays on screen.

refScreen = [1920 1080];

scr = get(0, 'ScreenSize'); % [1 1 width height] of the primary monitor
sx = scr(3) / refScreen(1);
sy = scr(4) / refScreen(2);

pos = [(refPos(1)-1)*sx + scr(1), (refPos(2)-1)*sy + scr(2), ...
       refPos(3)*sx, refPos(4)*sy];

% keep the window fully on screen
pos(3) = min(pos(3), scr(3));
pos(4) = min(pos(4), scr(4));
pos(1) = min(max(pos(1), scr(1)), scr(1) + scr(3) - pos(3));
pos(2) = min(max(pos(2), scr(2)), scr(2) + scr(4) - pos(4));

pos = round(pos);
end
