# Rewind Agent CLI launcher

This optional local launcher finds **Rewind Agent.app**, links its bundled `rewind-cli` as `rewind`, and forwards commands. Node.js 18+ is required. This package is private and is not published to npm.

Install the app from a successful [Mac build](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml), then run from the repository root:

```sh
node npm/bin/rewind.js status --json
node npm/bin/rewind.js --link-only
```

The launcher searches Applications and Spotlight using Rewind’s bundle identifier. Set `REWIND_APP` to an explicit app path to use a different location. It does not download or install the app and does not use sudo.

Run its tests with `npm test --prefix npm`.
