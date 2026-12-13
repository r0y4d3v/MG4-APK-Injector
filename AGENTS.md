# Repository Guidelines

## Project Structure & Module Organization

- `proxy_server.py` is the HTTPS interception proxy: TLS setup, upstream DNS, local APK delivery, and JSON response patching.
- `store_rules.json` defines `serve` and `patch` rules. Keep `apk_path`, `apk_size`, and displayed size fields consistent with the APK in `apk/`.
- `selftest.py` is the end-to-end regression suite. Certificate tools and captured fixtures live in `certs/`.
- `pki/` and `certs/` contain certificate-chain material. `setup.ps1` prepares Windows hosts and firewall settings; `README.md` and `docs/` provide operating guidance.

## Build, Test, and Development Commands

Use Python 3.10+ and install runtime dependencies:

```powershell
python -m pip install cryptography brotli
python proxy_server.py
python selftest.py
```

Run the proxy before `selftest.py`; it requires upstream access and the configured APK. A successful run reports zero failures. Use `python certs\e2e_patch_test.py` for patch regression and `python certs\verify_jsse.py` for optional Java TLS checks. On Windows, run `./setup.ps1 -Check` before `./setup.ps1 -All`; restore hosts with `./setup.ps1 -Restore`.

## Coding Style & Naming Conventions

Use four-space indentation, standard-library-first imports, `snake_case`, and uppercase module constants (for example, `LISTEN_PORT`). Preserve unmodified upstream responses and recompute headers after patching a body. No formatter or linter is configured. Keep PowerShell functions in `Verb-Noun` form and JSON at two-space indentation.

## Testing Guidelines

Add or update a focused `test_*` function in `selftest.py` when changing delivery, Range, TLS, or rewriting. Check headers and body bytes where applicable. For chain changes, also run the relevant `certs/` utility. Do not commit APKs, logs, `__pycache__/`, or generated `certs/chainpart*.pem` files.

## Commit & Pull Request Guidelines

The supplied checkout has no usable Git history, so no project convention can be inferred. Use concise imperative, scoped subjects, such as `proxy: preserve chunked response headers`, and keep commits focused. Pull requests should state traffic-flow changes, rule or certificate changes, validation results, and required Windows/admin or device setup. Include sanitized logs or screenshots for user-visible changes.

## Security & Configuration

Operate only on owned devices and an isolated hotspot. Treat `pki/`, `certs/keys/`, and private-key files as sensitive; never publish or add credentials without review. Apply host/domain updates consistently across `setup.ps1`, certificate SAN generation, and `store_rules.json`.
