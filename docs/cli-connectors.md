# Connected tools

QuietGPT can call tools from an MCP server over Streamable HTTP. LFM3 chooses a tool and its arguments in the chat. The confirmation card shows the operation, the server and the arguments before QuietGPT sends the call.

Tap the plug in the composer, enter your endpoint URL and any Bearer token, and select **Check connection**. Optionally enter a list of tool names separated by commas. Save the connection. When the plug is active, send your request as a normal chat message. Press and hold the plug to edit the connection.

The connector supports servers offering tools with string, integer, number and Boolean inputs. It uses HTTPS on iPhone and also accepts loopback HTTP in the simulator. The endpoint and token are stored together in the iOS Keychain.

## Example with an installed trenes CLI

Run the companion on a Mac with Python 3.12 or later, uv and the existing `trenes` executable. The companion exposes a station lookup and a direct-train search. It calls the installed executable with structured arguments and returns a small list of fares, departures and any operator errors.

```sh
export QUIETGPT_CLI_TOKEN="$(openssl rand -hex 32)"
printf '%s\n' "$QUIETGPT_CLI_TOKEN"
uv run --python 3.13 --script scripts/cli-bridge.py
```

In the iOS simulator use `http://127.0.0.1:8765/mcp` and the token printed in your terminal. Select **Check connection**. Try “Find direct trains from Madrid to Barcelona on 15 January 2027, from 09:00 to 13:00, for one adult. Sort by price.”

For a physical iPhone, make the companion reachable through a private HTTPS reverse proxy. For example, with the Mac and iPhone on the same Tailscale network, use [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve) in a second terminal:

```sh
tailscale serve 8765
```

Restart the companion from the first terminal with the hostname displayed by Serve, keeping the same token:

```sh
uv run --python 3.13 --script scripts/cli-bridge.py --public-host mac.example.ts.net
```

In QuietGPT enter `https://mac.example.ts.net/mcp` with your actual hostname and token. Keep the companion running when you use it.

## Other CLIs

For a CLI that already offers MCP over stdio, expose it with an authenticated Streamable HTTP proxy on its host and enter the proxy URL in QuietGPT. For a CLI with no MCP server, add a typed tool to the companion that invokes the installed program with a fixed subcommand and explicit argument values. A single MCP gateway can expose tools for several CLIs.
