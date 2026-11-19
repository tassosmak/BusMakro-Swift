# The shared-bus page (`tassosmak.github.io/b/`)

`index.html` is the page a shared bus, stop or trip link opens for someone without BusMakro.
It lives in the `tassosmak.github.io` repository at `/b/index.html`; this copy adds a live
countdown for a shared bus: when the bus (or the line's next one) reaches the stop, from
staseis-rt's open stop feed (`transit.haroldpoi.dev/v1/stops/<id>`, which allows browsers), counted
again every 15 seconds. To publish it, copy it over `/b/index.html` there.
