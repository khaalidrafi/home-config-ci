brightnessctl set 30%

emacs &

slstatus > /dev/null 2>&1 &

setxkbmap us,bd,ara -variant ,probhat, -option grp:rctrl_rshift_toggle

dunst &

cd ~
exec startdwm
