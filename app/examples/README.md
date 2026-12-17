# Docker exercise files

Run every command from `app/`. The build context is this directory, so `COPY` can see `package.json`, `app.js`, and `views/`. `.dockerignore` drops `node_modules`.

```bash
cd app
```

`../Dockerfile` is the app image. The files here are the lessons.

## 1. Build cache

`Dockerfile.cache-unordered` copies the whole directory, then runs `npm ci`. Any content change reruns the install.

`Dockerfile.cache` copies the lockfiles, installs, then copies `app.js` and `views/`. The npm download cache is mounted at `/root/.npm`.

```bash
docker build --progress=plain -f examples/Dockerfile.cache-unordered -t vervium:cache-slow .
docker build --progress=plain -f examples/Dockerfile.cache -t vervium:cache .
```

Build the fast file a second time without editing anything. Every step is cached:

```text
#9 [stage-0 4/6] RUN --mount=type=cache,target=/root/.npm     npm ci --omit=dev
#9 CACHED
#11 [stage-0 5/6] COPY app.js ./
#11 CACHED
#12 [stage-0 6/6] COPY views ./views
#12 CACHED
```

Change a file the fast image does not copy, then build both again. This run appended one line to `README.md` and restored it afterward.

The fast build stayed cached, including `npm ci` and `COPY app.js`. The slow build missed `COPY . .` and reinstalled:

```text
#9 [3/4] COPY . .
#10 [4/4] RUN npm ci --omit=dev
#10 1.572 added 68 packages, and audited 69 packages in 1s
```

On the first slow build the context was 8.13kB. The fast build sent 158 bytes. Image sizes from this machine:

```text
cache-slow   362MB
cache        358MB
```

`--no-cache` still reruns `npm ci` on the fast file. The mount is separate from the layer cache, so packages already in `/root/.npm` are not downloaded again.

### Cache use cases

Same idea as the secret files: each file is one situation, not another copy of the lesson.

**Native addons need compilers.** `Dockerfile.cache-apt` installs `python3`, `make`, and `g++` through an apt cache mount. The first build downloaded the packages:

```text
#10 2.701 Need to get 68.4 MB of archives.
```

`APT_MARK` exists only to bust that layer. The second build used the mounted debs:

```bash
docker build --progress=plain -f examples/Dockerfile.cache-apt --build-arg APT_MARK=2 -t vervium:cache-apt .
```

```text
#10 0.968 Need to get 0 B/68.4 MB of archives.
```

**Source is only an input.** `Dockerfile.cache-bind` bind-mounts the build context, copies `app.js` and `views/` out of the mount, and leaves everything else behind. `examples/`, `README.md`, and the systemd unit are not in the image:

```bash
docker build -f examples/Dockerfile.cache-bind -t vervium:cache-bind .
docker run --rm --entrypoint ls vervium:cache-bind
docker run --rm --entrypoint ls vervium:cache-bind views
```

```text
app.js
node_modules
package-lock.json
package.json
views
hello.ejs
```

**A CI runner starts empty.** `examples/cache-export.sh` writes the layer cache to a directory with `--cache-to type=local`. A later build on an empty builder reads it with `--cache-from type=local,src=/tmp/vervium-buildcache`.

```bash
sh examples/cache-export.sh /tmp/vervium-buildcache
```

```text
cache dir: /tmp/vervium-buildcache
index.json
blobs
oci-layout
```

## 2. Multi-stage build

`Dockerfile.multistage` has two images in one file. `--target dev` follows `deps-dev` (`npm ci`, which includes nodemon). `--target prod` follows `deps` (`npm ci --omit=dev`). With no `--target`, Docker builds the last stage, `prod`.

```bash
docker build --progress=plain -f examples/Dockerfile.multistage --target dev  -t vervium:dev  .
docker build --progress=plain -f examples/Dockerfile.multistage --target prod -t vervium:prod .
```

The prod log contains `deps` and `npm ci --omit=dev`. It does not build `deps-dev`. The dev log does the opposite.

```bash
docker run --rm --entrypoint npm vervium:dev  ls nodemon --depth=0
docker run --rm --entrypoint npm vervium:prod ls nodemon --depth=0
echo "prod exit:$?"
```

Dev exits 0:

```text
vervium-cloud-ai@ /usr/src/app
`-- nodemon@3.1.14
```

Prod exits 1. `npm ls` does that when the package is missing:

```text
vervium-cloud-ai@ /usr/src/app
`-- (empty)
```

Sizes from this machine: `dev` 358MB, `prod` 355MB. The gap is small because nodemon is small. The package list is the check that matters.

Run either image and request the page:

```bash
docker run --rm -p 8080:8080 vervium:prod
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8080/
```

Stop it with Ctrl-C, then repeat with `vervium:dev`. Both should print `200`. The dev log names nodemon.

### Multi-stage use cases

`Dockerfile.multistage` is the dev-tools case: nodemon in `dev`, omitted from `prod`. These three are the other situations.

**The build needs a tool the running app does not.** `Dockerfile.multistage-toolchain` installs `git` and runs `node --check` in `build`. `runtime` copies `node_modules`, `app.js`, and `views/`. A plain build is `runtime`, because it is last.

```bash
docker build -f examples/Dockerfile.multistage-toolchain --target build -t vervium:toolchain-build .
docker build -f examples/Dockerfile.multistage-toolchain -t vervium:toolchain .
docker run --rm --entrypoint git vervium:toolchain-build --version
docker run --rm --entrypoint sh vervium:toolchain -c 'command -v git || echo no-git'
```

```text
git version 2.39.5
no-git
```

**A debug image can have extra tools.** `Dockerfile.multistage-debug` adds `curl` only on `debug`. `debug` is last, so a plain build is the debug image. Pass `--target prod` for the small one.

```bash
docker build -f examples/Dockerfile.multistage-debug --target prod  -t vervium:debug-prod .
docker build -f examples/Dockerfile.multistage-debug --target debug -t vervium:debug .
docker run --rm --entrypoint sh vervium:debug-prod -c 'command -v curl || echo no-curl'
docker run --rm --entrypoint curl vervium:debug --version
```

```text
no-curl
curl 7.88.1 (aarch64-unknown-linux-gnu) libcurl/7.88.1 OpenSSL/3.0.22 zlib/1.2.13 brotli/1.0.9 zstd/1.5.4 libidn2/2.3.3 libpsl/0.21.2 (+libidn2/2.3.3) libssh2/1.10.0 nghttp2/1.52.0 librtmp/2.3 OpenLDAP/2.5.13
```

**One stage generates a file, the next copies only that file.** `Dockerfile.multistage-artifact` writes `build.json` from `package.json` in `generate`. `runtime` copies `build.json` and does not copy the generator's work directory.

```bash
docker build -f examples/Dockerfile.multistage-artifact -t vervium:artifact .
docker run --rm --entrypoint cat vervium:artifact build.json
```

```text
{"name":"vervium-cloud-ai","ok":true}
```

## 3. Build secrets

`Dockerfile.leak` stores the value in the image. `Dockerfile.secret` can read it only while that `RUN` executes.

Use a fake value. This file is 21 bytes:

```bash
echo -n 'super-secret-demo-key' > /tmp/api_key.txt
```

Leak:

```bash
docker build -f examples/Dockerfile.leak \
  --build-arg API_KEY=super-secret-demo-key \
  -t vervium:leak .

docker image inspect vervium:leak --format '{{range .Config.Env}}{{println .}}{{end}}'
```

The image config contains the key:

```text
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
API_KEY=super-secret-demo-key
```

Secret:

```bash
docker build --progress=plain --no-cache \
  -f examples/Dockerfile.secret \
  --secret id=api_key,src=/tmp/api_key.txt \
  -t vervium:secret .
```

`--no-cache` is only so the `echo` runs again. A repeat build marks that step `CACHED` and does not print the line. The first run printed:

```text
#7 0.073 build saw 21 bytes
```

The running container has no secret, and the image config has no `API_KEY`:

```bash
docker run --rm vervium:secret sh -c 'ls /run/secrets 2>/dev/null || echo "no secrets at runtime"'
docker image inspect vervium:secret --format '{{range .Config.Env}}{{println .}}{{end}}'
```

```text
no secrets at runtime
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
```

`ls` exits 1 because the directory is absent. That is the successful check. Docker may then suggest `docker ai` to debug it. There is nothing to fix.

### Secret use cases

These three files show a secret mount for a credential the build needs, then drops. This app has no private package, private Git dependency, or S3 bucket, so the builds fail before an image is produced.

```bash
docker build -f examples/Dockerfile.npm-private --secret id=npmrc,src=$HOME/.npmrc -t vervium:npm .
docker build -f examples/Dockerfile.git-ssh --ssh default -t vervium:git .
docker build -f examples/Dockerfile.s3-fetch --secret id=aws,src=$HOME/.aws/credentials -t vervium:s3 .
```

What each file mounts:

| File | Mount | Left in the image |
|---|---|---|
| `Dockerfile.npm-private` | `~/.npmrc` at `/root/.npmrc` for `npm ci` | the installed package, not the token |
| `Dockerfile.git-ssh` | your SSH agent, via `--ssh default` | `node_modules`, not `git` or the key. `prod` starts from `base` |
| `Dockerfile.s3-fetch` | `~/.aws/credentials` in the `fetch` stage | the downloaded `.mmdb` file, not the credentials |
