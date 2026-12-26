<img src="plugin/assets/icon.png" alt="Earshot logo" width="128" align="right">

# Earshot

Voice chat for [Calcite](https://github.com/ellipog/calcite) Minecraft servers. Players who have
the [Simple Voice Chat](https://modrinth.com/plugin/simple-voice-chat) mod join and talk, as they
would on a Java server with its plugin.

**Earshot is unofficial. It isn't made by, endorsed by or affiliated with the author of Simple
Voice Chat.** It's an independent implementation of the server side of the mod's protocol, and
contains none of the mod's code or assets.

- Proximity voice and whispering
- Groups: normal, open and isolated, with passwords
- Muted and disabled icons, and permissions that force them
- Spectator features
- `/voicechat` commands, including a connection test for operators
- The server list voice ping, and optionally the 2.5 and 2.6 versions of the mod

## Requirements

- Calcite for Minecraft 26.4.1. Tested with Calcite 1.0.0; the plugin needs plugin API 1.22.
- Linux x64 for the released bundle.
- A UDP port your players can reach (24454 by default).
- On each player's computer, the Simple Voice Chat mod. 2.7.x works as it is. **2.6.x, which
  includes the current release for 26.4.1 (2.6.28), needs `backwards_compatibility = true`** in the
  config. Players without the mod play as usual.

## Install

1. Put `earshot.calcite` from the [releases](https://github.com/XenonIsAwesome/earshot/releases)
   in the server's `plugins` folder.
2. Start the server. It writes `plugins/earshot/config.toml`.
3. Open the voice port for **UDP** (see below).

The log says `Voice chat is ready on UDP port 24454` once it's working. The plugin downloads
nothing and makes no outbound connections.

### Capabilities

The plugin asks for `live`, `udp_listen`, `modded_clients`, `commands`, `persistence` and
`raw_packets` (which is why its `plugin.toml` names protocol 779). A server with default settings
grants them. With `require-trusted-plugins=true`, two things are needed, as it's a native plugin:

`calcite.properties`:

```properties
require-trusted-plugins=true
trusted-plugins=earshot
```

`plugins/capabilities.toml`:

```toml
[plugins.earshot]
grant = ["udp_listen"]
```

No change to the tick budget is needed.

### Firewall and port forwarding

Voice travels over UDP on a port of its own, not the game's TCP port. Allow incoming UDP on it
(`sudo ufw allow 24454/udp`, for example), and on a home network forward that UDP port to the
server. On a hosting panel you may need to ask for a second port. If players reach voice at another
address or port than the game's, set `voice_host`.

Check a player's connection with `/voicechat test <player>`.

## Configuration

`plugins/earshot/config.toml` uses the key names of the mod's server settings. Run
`/plugin reload earshot` or restart after changing it. Players stay connected to voice across a
reload.

| Key | Default | Meaning |
| --- | --- | --- |
| `port` | 24454 | UDP port for voice. -1 uses the Minecraft port's number |
| `bind_address` | "" | IP address to listen on; "" uses `server-ip` or all addresses, "*" all (IPv4 and IPv6) |
| `max_voice_distance` | 48.0 | How far speech carries, in blocks |
| `whisper_distance` | 24.0 | How far a whisper carries |
| `codec` | "VOIP" | Opus mode: `VOIP`, `AUDIO` or `RESTRICTED_LOWDELAY` |
| `mtu_size` | 1275 | Largest voice packet, 512 to 2048 bytes |
| `tcp_rate_limit` | 16 | Voice payloads a player may send per second before a kick; -1 is off |
| `keep_alive` | 1000 | Milliseconds between keep-alives, at least 1000 |
| `enable_groups` | true | Whether players may use groups |
| `voice_host` | "" | `host` or `host:port` clients use for voice, if it differs |
| `allow_recording` | true | Whether clients may record |
| `spectator_interaction` | false | Spectators are heard from where they are |
| `spectator_player_possession` | false | A spectator in a player's view is heard by that player |
| `force_voice_chat` | false | Kick players without a compatible mod after `login_timeout` |
| `login_timeout` | 10000 | Milliseconds |
| `broadcast_range` | -1.0 | How far sound packets are sent; -1 is as far as they're heard |
| `allow_pings` | true | Answer the server list voice ping |
| `backwards_compatibility` | false | Let the 2.5 and 2.6 versions of the mod connect |
| `kick_message`, `mod_required_message`, `incompatible_message`, `rate_limit_message` | | The messages players see |

## Commands

| Command | Who | Does |
| --- | --- | --- |
| `/voicechat help` | everyone | Lists the commands |
| `/voicechat test <player>` | operators | Sends test packets to a player and reports loss and delay |
| `/voicechat invite <player>` | everyone | Invites a player to your group |
| `/voicechat join <group> [password]` | everyone | Joins a group |
| `/voicechat leave` | everyone | Leaves your group |

## Permissions

| Permission | Default |
| --- | --- |
| `voicechat.listen` | everyone |
| `voicechat.speak` | everyone |
| `voicechat.groups` | everyone |
| `voicechat.admin` | operators |

Changes apply within half a second; a player without `speak` or `listen` shows as force muted or
disabled.

## Limits

Calcite's UDP listener bounds what the plugin can receive, and drops the rest without saying so:

- Datagrams reach the plugin in batches, once a tick (so up to 50 ms of added delay).
- At most 256 datagrams and 256 KiB per batch, and 32 datagrams and 32 KiB per peer.
- At most 4096 bytes per datagram, and 1024 peers. Idle peers expire.
- The listener isn't available while `record-inputs` records or a replay runs, so voice doesn't work then.

Positions used for routing may be one tick old.

### Load test

50 connected players, on a 4-core Linux container that also ran the simulated clients (Calcite
1.0.0, 30 seconds each, 20 ms frames):

| Speakers | Packets delivered | Added delay, median / p99 / worst | Tick time p99 |
| --- | --- | --- | --- |
| 10 | 735,000 of 735,000 | 33 / 53 / 55 ms | 10 ms |
| all 50 | 3,675,000 of 3,675,000 | 45 / 64 / 73 ms | 24 ms |

The delay includes the simulated client's own handling. The 10-speaker figures repeat well. With
all 50 speaking the server is near what this machine can do, and results vary: another run lost
0.058% of packets, with a p99 delay of 112 ms and a p99 tick time of 62 ms (below 20 ticks a
second), though nothing crashed or was disabled. Treat somewhere around 50 simultaneous speakers as
the limit on four cores. Run it yourself:

```bash
calx run --release tests/load.calx
```

## Differences from Simple Voice Chat

- **Vanish plugins aren't detected.** Calcite offers no way to ask whether a player is hidden, so a
  hidden player still shows in the voice chat player list and can be heard.
- The mod's `use_natives` and `packet_queue_size` settings aren't supported; they tune its Java
  implementation.
- The addon API and the relay (proxy) process aren't provided. Nothing is known to prevent the
  mod's proxy plugins from working, but it isn't tested.
- Command and system messages are Earshot's own English text.
- Group names and passwords refuse control, format and private-use characters, but not code points
  Unicode hasn't assigned yet.
- The mod's server drops microphone audio older than 500 ms. Calcite's datagrams carry no arrival
  time, so Earshot instead drops audio that arrives after a tick has taken over 500 ms.
- The reply with a new player's secret waits for their client to announce its channels, for at
  most a second.
- The plugin is native code, not WebAssembly: see [docs/decisions.md](docs/decisions.md).

## Security notes

- In offline mode anyone can join under any name. Voice encryption doesn't make up for that.
- Each voice connection has its own random key, sent over the game connection. Without
  encryption there (offline mode, or a proxy that doesn't encrypt), whoever can read the game
  traffic can read the key.
- Group passwords are kept in the server's session data for the length of the run, and for
  persistent groups across a reload.
- A native plugin runs without a sandbox. Capability grants don't contain it.

## Building and testing

You need [Calx](https://calxlang.com) (a nightly; tested with 0.1.0-nightly.202612252353).

```bash
calx run --release tools/setup.calx
```

That puts the newest Calcite and its plugin SDK in `run/`. Then:

```bash
calx run --release tools/bundle.calx
```

makes `run/earshot.calcite`, and `tools/serve.calx` starts a server with it.

Tests:

```bash
(cd plugin && calx test tests.calx)
```

```bash
calx run --release tests/integration.calx
```

```bash
client-test/run.sh
```

The last runs two real Fabric clients with the mod against the server, headless. It needs JDK 25,
PulseAudio, `sox` and `xvfb-run`, and downloads Minecraft and the mod from their official sources.
The test server accepts Minecraft's EULA, which is meant for disposable test servers only. See
[docs/manual-test.md](docs/manual-test.md) for the checks that need real microphones.

If a build fails to link with `undefined symbol: wire__...` after changing the code, run
`calx clean` or delete `~/.cache/calx`.

## License

[MIT](LICENSE).
