# LapEE

A PermawebOS LapEE image (x86_64, TPM). The operator config is a file on the
image's EFI partition.

Apply: in a `permaweb/os` checkout, save `lapee.json` as `config.json` beside
the Makefile and run `make operator-config-apply IMAGE=<image>`; it copies
the file to `EFI/boot/config.json` on the image. The init rejects
the top-level keys `load-remote-devices`, `preloaded-store`, `forge-bootstrap`
and `loaded-device-store`, and `measurement-body-source` anywhere;
`tools/targets-check.sh` runs that validator.

Read the measurement after boot:

```sh
curl -H 'accept: application/json' http://<node>:8734/~meta@1.0/info/trusted-devices
curl -H 'accept: application/json' -H 'accept-bundle: true' http://<node>:8734/~measurement@1.0/boot
curl -H 'accept: application/json' http://<node>:8734/~tpm@2.0a/info
```

The pin is part of the measured node message and moves PCR 15.
