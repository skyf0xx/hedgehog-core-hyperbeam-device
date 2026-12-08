# SNP

A PermawebOS SNP image (AMD SEV-SNP). It shares the LapEE Linux appliance, the
EFI-partition operator config path and the same init validator.

Apply: in a `permaweb/os` checkout, save `snp.json` as `config.json` beside
the Makefile and run `make operator-config-apply IMAGE=<snp image>`; the
config lands in the image file that is attached to the VM. The LapEE USB
provisioning flow does not apply to SNP.

Read the measurement after boot:

```sh
curl -H 'accept: application/json' http://<node>:8734/~meta@1.0/info/trusted-devices
curl -H 'accept: application/json' -H 'accept-bundle: true' http://<node>:8734/~measurement@1.0/boot
```

The report comes from `~snp@1.0` through `~measurement@1.0` and needs SNP
hardware to produce.
