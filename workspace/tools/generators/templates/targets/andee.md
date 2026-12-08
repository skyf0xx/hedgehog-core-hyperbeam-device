# AndEE

The PermawebOS Android app (`org.permaweb.andee`). The pin file is an overlay
merged over the app's base config at the next process start. The merge strips
`store`, `store-defaults`, `priv-store`, `match-index`, `arweave-index-store`,
`access-remote-cache-for-client`, `cache-control`, `forge-bootstrap`,
`http-extra-opts`, `load-remote-devices`, `loaded-device-store`,
`measurement-body-source`, `preloaded-devices-index` and `preloaded-store`, so
the overlay is the pin alone and the device bytes come through the base
config's Arweave stores.

Apply: stage the overlay, then confirm "Save setup" in the app and restart it.

```sh
adb shell am start -a org.permaweb.andee.action.IMPORT_CONFIG \
  --es config-b64 "$(base64 < targets/andee.json | tr '+/' '-_' | tr -d '=\n')"
```

Read the measurement after restart (the app forwards port 8734 with
`adb forward tcp:28734 tcp:8734`):

```sh
curl -H 'accept: application/json' http://127.0.0.1:28734/~meta@1.0/info/trusted-devices
curl -H 'accept: application/json' -H 'accept-bundle: true' http://127.0.0.1:28734/~measurement@1.0/boot
```

`~measurement@1.0/boot` carries `body.node.trusted-devices` (the pin) and
`body.system.app.artifact-identity` (the APK digests).
