brightnessctl set 30%

emacs &

slstatus > /dev/null 2>&1 &

setxkbmap us,bd,ara -variant ,probhat, -option grp:rctrl_rshift_toggle

dunst &

# ModelFisher + GoModel gateway; needs ~/.env in ~/modelfisher (created on USB).
if [[ -f "$HOME/modelfisher/docker-compose.yml" ]]; then
    (cd "$HOME/modelfisher" && docker compose up gomodel -d)
fi

cd ~
exec startdwm
