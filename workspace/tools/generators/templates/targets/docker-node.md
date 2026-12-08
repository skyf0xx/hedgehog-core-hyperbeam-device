# docker-node

A Docker node: a HyperBEAM node run from the minimal image in `node/`
(devices built in, no pin needed) or from a stock image of the kernel, which
loads each device by the implementation ID in `docker-node.json`.

Apply: mount the file as the node's config.

```sh
docker run -d -p 8734:8734 -e HB_KEY_JSON="$(cat key.json)" \
  -v "$PWD/targets/docker-node.json":/app/config.json:ro <node image>
```

Read the pins the node holds:

```sh
curl -H 'accept: application/json' http://localhost:8734/~meta@1.0/info/trusted-devices
```

The node image has no measurement; `~meta@1.0/info` shows its operator
address and config.
