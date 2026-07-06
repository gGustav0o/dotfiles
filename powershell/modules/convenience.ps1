# ----- Convenience functions -----

function c {
    Clear-Host
}

function reload-profile {
    . $PROFILE
}

function edit-profile {
    nano $PROFILE
}

function edit-wezterm {
    nano $global:DotfilesPaths.WezTermConfig
}
