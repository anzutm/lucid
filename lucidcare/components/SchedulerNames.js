function key(name) {
    return String(name || "").toLowerCase().replace(/^scx_/, "").split("_")[0];
}

function format(name) {
    const clean = String(name || "").replace(/^scx_/i, "");
    const versioned = /^(.+?)_([0-9]+(?:\.[0-9]+)+(?:[-+][a-zA-Z0-9.-]+)?)(?:_.*)?$/.exec(clean);
    return versioned ? versioned[1] + " " + versioned[2] : clean;
}

function label(name) {
    return "Scheduler: " + (format(name) || "tidak tersedia");
}
