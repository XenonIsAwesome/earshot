# Earshot: Simple Voice Chat server for Calcite

**This file lives at `docs/SPEC.md` in the Earshot repository, `git@github.com:XenonIsAwesome/earshot.git`.** If it was handed to you outside the repo, commit it there first.

## 1. Summary

Earshot is a [Calcite](https://github.com/ellipog/calcite) plugin that implements the **server side** of [Simple Voice Chat](https://github.com/henkelmax/simple-voice-chat) (SVC). Players with the unmodified SVC client mod join a Calcite server and get voice chat that behaves like a Java server running SVC.

## 2. Background and references

Calcite is a Minecraft Java 26.4.1 server (protocol 779) written in Calx. Java mods and Bukkit plugins don't run on it, so SVC must be reimplemented against Calcite's plugin API.

Read these before designing:

- Calcite: https://github.com/ellipog/calcite (`docs/plugins/`, especially `raw-packets.md`, `async-io.md`, `api/`, `commands-and-permissions.md`, `capabilities-and-budgets.md`, `packaging.md`, `testing.md`; SDK in `plugins/sdk/`)
- Plugin docs: https://calcitemc.com/docs/plugins and https://calcitemc.com/docs/first-plugin
- Example plugin to follow for layout, tooling and CI: https://github.com/ellipog/nowhere/tree/main (`plugin/`, `tools/setup.calx`, `tools/serve.calx`, `tools/bundle.calx`, `tools/bot.calx`, `.github/workflows/check.yml`)
- SVC: https://github.com/henkelmax/simple-voice-chat. **The Java source is the reference for behavior.** Relevant parts: `common/.../net/`, `voice/common/`, `voice/server/`, `command/`, `permission/`, `config/ServerConfig.java`, `legacy/`, `debug/PingHandler.java`.

Facts below were read from these repos on 2026-12-26. Verify them against the current source. Where this spec and the SVC source disagree on a wire format or behavior, follow the source and note it in the README.

**Licensing.** SVC is "All Rights Reserved". Write an original implementation of its protocol and behavior. Do not copy or transliterate its code, and do not include its assets, translation files or message texts. License Earshot under MIT. The README and store description must say it is unofficial and not affiliated with SVC's author.

## 3. Scope

**In scope (v1):** full parity with SVC's server features as seen by players and admins: proximity voice, whispering, groups (with passwords and all types), mute and state sync, spectator features, commands, permissions, configuration, server-list voice ping, the connection test, and backwards compatibility with older SVC clients.

**Out of scope:**
- Any addon API, events or services for other plugins. Because of this, volume categories, persistent or hidden groups created by addons, and custom audio channels are not needed.
- A separate relay process, or changes to Calcite's UDP delivery.
- Any client mod.
- Submitting to the Calcite plugin store (prepare it only).
- Velocity proxy support of our own. Don't break compatibility with SVC's proxy plugin, but no testing is required.

## 4. Decisions already made

| Topic | Decision |
| --- | --- |
| Architecture | Pure Calcite plugin, one `.calcite` file. Accept that incoming UDP arrives once per tick |
| Name | Earshot (plugin id `earshot`) |
| Repository | `git@github.com:XenonIsAwesome/earshot.git` (public GitHub) |
| Audience | Public release; works on internet-connected and air-gapped servers |
| Scale | Built and load-tested for about 50 players using voice |
| Testing | Protocol tests plus the real client mod in CI |
| Secure randomness | If Calcite offers no secure source, do the best possible inside the plugin and document it |
| Store | Store-ready only; the owner submits |

## 5. Requirements

### 5.1 Handshake over custom payloads

All channels use the `voicechat:` namespace. Register them at load (capability `modded_clients`) so clients see them in `minecraft:register`.

| Channel | Direction | Body |
| --- | --- | --- |
| `request_secret` | to server | int compatibility version |
| `secret` | to client | secret (16 bytes), connection UUID, int voice port, player UUID, byte codec, int MTU, double distance, int keep-alive, bool groups enabled, string voice host, bool allow recording |
| `client_state` | to server | bool muted, bool disabled |
| `state` | to client | PlayerState |
| `states` | to client | int count, PlayerState × count |
| `remove_state` | to client | UUID |
| `create_group` | to server | string name (max 24), bool has password, [string password], short type |
| `set_group` | to server | UUID group, bool has password, [string password] |
| `leave_group` | to server | empty |
| `joined_group` | to client | bool has group, [UUID], bool wrong password |
| `add_group` | to client | UUID, string name, bool has password, bool persistent, bool hidden, short type |
| `remove_group` | to client | UUID |

- PlayerState: flags byte (bit 0 muted, 1 force muted, 2 disabled, 3 force disabled, 4 disconnected, 5 has group), UUID, string name, [group UUID].
- Group type: 0 normal, 1 open, 2 isolated.
- Integers are big-endian; strings and byte arrays are VarInt-prefixed, as in Minecraft's `FriendlyByteBuf`.
- The current compatibility version is **21** (SVC 2.7.x). An incompatible client gets a chat message saying which version it needs, and receives nothing else.
- On a valid `request_secret`: create a connection UUID and AES key for the player, send all groups and visible player states, then send `secret`. A repeated request while a secret exists is ignored and logged with a cooldown.
- Never send `voicechat:` payloads to a client that hasn't passed the version check.
- Rate limit incoming payloads per player (`tcp_rate_limit` per second, averaged over 5 s; -1 disables) and kick on excess.
- Malformed payloads and UDP datagrams are dropped. They must never fault the plugin.

### 5.2 UDP protocol

- Client to server: byte `0xFF`, connection UUID, byte array of (12-byte IV + AES-128-GCM ciphertext and 128-bit tag).
- Server to client: byte `0xFF`, byte array of the same encrypted form.
- Plaintext: one packet type byte, then the body.

| ID | Packet | Body |
| --- | --- | --- |
| 0x1 | Mic | opus bytes (max 1275), long sequence, bool whispering |
| 0x2 | PlayerSound | channel UUID, sender UUID, opus, long sequence, float distance, flags (1 whisper, 2 has category), [string] |
| 0x3 | GroupSound | channel UUID, sender UUID, opus, long sequence, flags, [string] |
| 0x4 | LocationSound | channel UUID, sender UUID, 3 doubles, opus, long sequence, float distance, flags, [string] |
| 0x5 | Authenticate | empty |
| 0x6 | AuthenticateAck | 16-byte nonce |
| 0x7 | Ping | UUID, long timestamp |
| 0x8 | KeepAlive | empty |
| 0x9 | ConnectionCheck | 16-byte nonce |
| 0xA | ConnectionCheckAck | empty |

The server never decodes or re-encodes Opus. It forwards the bytes.

**Connection sequence**
1. `Authenticate` → reply `AuthenticateAck` with a nonce. No connection exists yet.
2. `ConnectionCheck` with the correct nonce from the same endpoint → create the connection, mark the player connected, broadcast the state, reply `ConnectionCheckAck`. Repeats from the same endpoint are acknowledged again.
3. `Mic`, `Ping` and `KeepAlive` are accepted only from the connection's endpoint.

Calcite never gives a plugin the peer's address, only a per-endpoint routing label. So compute the nonce as the first 16 bytes of HMAC-SHA256(server key, connection UUID ‖ routing label), and use the label as the endpoint identity. Compare nonces in constant time.

**Keep-alive and limits**
- Send `KeepAlive` every `keep_alive` ms. A connection silent for 10 × `keep_alive` is dropped: its secret is removed, the state becomes disconnected, and a fresh `secret` is sent so the client reconnects.
- More than 100 UDP packets per second per player (averaged over 5 s) removes the connection and kicks the player.
- Mic packets older than 500 ms when processed are dropped.

**Server-list ping** (`allow_pings`): a datagram starting `0xFF` followed by connection UUID `58bc9ae9-c7a8-45e4-a11c-efbb67199425` is unencrypted. Its byte array holds a UUID and a long; reply with just those 24 bytes.

### 5.3 Audio routing

- A speaker who is force muted or force disabled is ignored.
- **In a group:** send `GroupSound` (channel = sender UUID) to every other member. If the group type is open, also do proximity routing.
- **Proximity:** distance is `whisper_distance` when whispering, else `max_voice_distance`. Receivers are players in the same world within the broadcast range, excluding the speaker, members of the speaker's group, and members of isolated groups. Broadcast range is `broadcast_range`, or `max_voice_distance` + 1 when negative, and never less than the packet's distance.
- A receiver with no connection, or whose state is disabled, force disabled or disconnected, gets nothing.
- **Spectators:** with `spectator_player_possession`, a spectator viewing through another player is heard only by that player, as `GroupSound`. Otherwise, with `spectator_interaction`, others hear the spectator as `LocationSound` from the spectator's eye position. Otherwise follow exactly what the SVC source does for spectators. The plugin API may not expose a spectator's camera target; if not, observe it through the outgoing camera packet (`raw_packets`).

### 5.4 Player states

- Every online player has a state, initially disconnected, whether or not they have the mod. Broadcast it on join and on every change; send `remove_state` on quit.
- `client_state` updates muted and disabled and is rebroadcast only when something changed.
- Force muted = lacks the speak permission. Force disabled = lacks the listen permission. Re-check every 500 ms.
- If Calcite lets one player be hidden from another (vanish), don't reveal the hidden player's state to that observer. If it can't be detected, document that.

### 5.5 Groups

- Honor `enable_groups` and the groups permission (show the player a message when refused).
- Names must match `^[^\p{C}\s][^\p{C}]{0,23}$`; passwords `^[^\p{C}]{1,256}$`. Reject invalid ones and log it.
- Creating a group joins it. Joining the current group is a no-op. A wrong password sends `joined_group(none, wrong password = true)`.
- A group is removed, and `remove_group` sent, as soon as it has no members (after leave, switch or quit).

### 5.6 Commands

| Command | Behavior |
| --- | --- |
| `/voicechat`, `/voicechat help` | Lists the subcommands the sender may use |
| `/voicechat test <player>` | Admin only, console allowed. 100 pings, one every 50 ms; reports average round trip and packet loss after at most 6 s. Refuses a second concurrent test on the same player |
| `/voicechat invite <player>` | Sends a clickable invite that runs `join` with the group ID and, if set, password |
| `/voicechat join <uuid or name> [password]` | Name suggestions. Errors for an unknown or ambiguous name |
| `/voicechat leave` | Leaves the current group |

Cover the same error cases as SVC: sender without the mod, target without the mod, target not connected, not in a group, groups disabled, no permission, console running a player-only command. Write your own English texts.

### 5.7 Permissions

| Node | Default |
| --- | --- |
| `voicechat.listen`, `voicechat.speak`, `voicechat.groups` | everyone |
| `voicechat.admin` | operators |

If Calcite requires nodes to be prefixed with the plugin id, use `earshot.*` and document it.

### 5.8 Configuration

`plugins/earshot/config.toml`, with a commented default file and SVC's key names so admins can carry values over. Out-of-range values are clamped or rejected with a clear log line.

| Key | Default | Range or values |
| --- | --- | --- |
| `port` | 24454 | -1 (use the Minecraft port number) or 1024–65535 (Calcite's UDP minimum) |
| `bind_address` | `""` | Empty uses `server-ip`, or all addresses if that's empty or loopback; `*` is all. IP literals only |
| `max_voice_distance` | 48 | 1 – 1000000 |
| `whisper_distance` | 24 | 1 – 1000000 |
| `codec` | `VOIP` | `VOIP`, `AUDIO`, `RESTRICTED_LOWDELAY` (sent as 0, 1, 2) |
| `mtu_size` | 1275 | 512 – 2048 |
| `tcp_rate_limit` | 16 | -1 – 1024 |
| `keep_alive` | 1000 | 1000 and up |
| `enable_groups` | true | |
| `voice_host` | `""` | Passed to the client |
| `allow_recording` | true | |
| `spectator_interaction` | false | |
| `spectator_player_possession` | false | |
| `force_voice_chat` | false | Kick players without a compatible mod after `login_timeout` |
| `login_timeout` | 10000 ms | 100 and up |
| `broadcast_range` | -1 | -1 and up |
| `allow_pings` | true | |
| `backwards_compatibility` | false | Accept older SVC versions, translating payloads and voice packets as `legacy/` does |

`use_natives` and `packet_queue_size` have no meaning here; list them in the README as not supported. The kick and "mod required" messages must be configurable.

### 5.9 Lifecycle

- When the server is in offline mode, warn at startup that voice encryption is not secure.
- A UDP bind failure is logged clearly, with the likely cause, and leaves the game server running.
- After `/plugin reload` or a Calcite restart that keeps players connected, voice comes back without anyone rejoining.
- Quitting removes the secret, connection, state and rate limit entries. No unbounded growth over long uptimes.

## 6. Architecture and constraints

- Written in Calx against `calcite_v1`. Compare WASM and native builds by benchmark. Prefer WASM (sandboxed and portable) if it meets 7.3; record the decision.
- Keep modules separate and testable: wire codecs, crypto, sessions, routing, groups, commands, config. Routing and codecs must be testable without a server.
- Declare only the capabilities used. Expect `modded_clients`, `udp_listen`, `commands`, `events`, `messaging`, and `raw_packets` only if needed (then set `protocol = [779]`). The README must show the `plugins/capabilities.toml` grant needed under `require-trusted-plugins=true`, and any `tick-budget-ms` change.
- No downloads and no outbound network at runtime. Installing is copying one file.

## 7. Calcite limits to design around

7.1 **UDP listener** (`async_udp_listen`): started from the global instance only; batches arrive once per tick; 256 datagrams and 256 KiB per batch; 32 datagrams and 32 KiB per peer per batch; 4096 bytes per datagram; 1024 recent peers; peers expire after about 1200 idle collections; unavailable while `record-inputs` is recording or replaying. Excess datagrams are dropped silently. Say all this in the README where it affects admins.

7.2 **Scopes.** Voice routing runs globally, while player positions, worlds, game modes and permissions may only be readable or fresh in other scopes. Design the data flow deliberately; a snapshot at most one tick old is acceptable.

7.3 **Performance targets**, measured by a load test with 50 connected voice clients:
- 10 players speaking at once, all in range of everyone (about 24,500 outgoing packets per second), with no dropped packets, the server staying at 20 TPS, and the plugin never disabled for exceeding its budget.
- Server-added delay (datagram arrival to forwarded send) of at most 60 ms at the 99th percentile.
- With all 50 speaking, the plugin may shed load but must not crash or be disabled. Report the measured limit in the README.

Outgoing encryption is the likely bottleneck. If Calcite's limits make a target impossible, measure it, document it and report it to the owner rather than silently lowering it.

7.4 **Randomness and crypto.** `random_bytes` and `random_u64` come from the plugin's "own stream", which appears to be seeded from the world seed. Check this first. Secrets, connection UUIDs, IVs and the nonce key must not be predictable from it.
- If a secure source exists (Calcite, Calx `std.crypto` or WASI), use it.
- If none does, seed a standard CSPRNG construction in the plugin from every unpredictable input available, and document the weaker guarantee prominently in the README. Do not patch Calcite.
- In every case, a key and IV pair must never repeat, including across restarts and reloads.
- If AES-GCM and HMAC-SHA256 aren't available, implement them and verify against published NIST and RFC test vectors.

## 8. Testing

1. **Unit tests** (`calx test`): every payload and packet round trip, fixed byte fixtures derived from SVC's formats, malformed input, crypto vectors, routing matrix (distance, whisper, worlds, each group type, spectators, permissions), group lifecycle, rate limits, config parsing.
2. **Integration tests**: run the newest Calcite with the plugin and drive it with fake clients (extend the approach in nowhere's `tools/bot.calx`) that speak both Minecraft and the voice protocol. Cover handshake, two and more clients hearing each other, groups, commands, reconnect after timeout, and reload.
3. **Real-client test in CI**: run Calcite and a headless Fabric client with the real SVC mod (Fabric Loom dev environment and client game tests, under Xvfb). Assert that the mod reaches connected state and sees groups and player states. With two clients and a virtual audio device, also check that audio from one reaches the other; if that proves impractical, explain why and leave audio to tests 1 and 2.
4. **Load test** for 7.3, runnable with one command.

Rules for test 3:
- The game and the SVC mod are downloaded from their official sources during the run. Never commit, publish, cache publicly or upload them as artifacts.
- No real Microsoft account or credentials.
- The owner has approved the CI test server setting `eula=true` on their behalf. This covers disposable test servers only.
- Pin the SVC mod version and Minecraft 26.4.1.

Also add `docs/manual-test.md`: a short checklist for the owner to try voice with real microphones.

## 9. Build, release and delivery

- Layout and tools modeled on `nowhere`: `plugin/`, `tools/setup.calx`, `tools/serve.calx`, `tools/bundle.calx`.
- GitHub Actions: build, unit and integration tests, and the real-client job on every pull request and push to `main`.
- A tag workflow publishes a GitHub Release with `earshot.calcite` and its SHA-256.
- Store-ready: `[directory]` table in `plugin.toml` (summary, category, tags, links, MIT license, commands, compatibility stating that players need the SVC mod, port marking if the format has one), a description file and icon made by you. Don't submit anything.
- README: install, firewall and port forwarding (UDP), configuration, commands, permissions, capability grants, limits, differences from SVC, security notes, building.

## 10. How to work

Work autonomously through these milestones, committing as you go. Ask the owner only if a requirement is impossible or you need access you don't have.

1. Spike: prove a plugin can receive a `voicechat:` payload, receive and reply over UDP, and do the crypto within budget. Resolve 7.4.
2. Handshake and proximity voice with the real mod.
3. Groups, states, permissions, commands.
4. Spectators, config, ping, test command, backwards compatibility.
5. Load test, CI, docs, release files.

Work in `git@github.com:XenonIsAwesome/earshot.git` (use the HTTPS URL if SSH isn't available). If it's empty, put a minimal skeleton and this spec on `main`; then do the work on a branch. If you can't access or push to it, ask the owner.

## 11. Acceptance criteria

- [ ] An unmodified SVC 2.7.x client on a Calcite 26.4.1 server connects and shows no errors.
- [ ] Proximity, whisper and all three group types sound as they do on a Java SVC server.
- [ ] Every requirement in section 5 is implemented and tested.
- [ ] The targets in 7.3 are met, or the shortfall is measured and reported.
- [ ] CI is green, including the real-client job.
- [ ] One `.calcite` file installs on a server with no internet access.
- [ ] No SVC code, assets or game files are in the repository or releases.

## 12. Assumptions

- MIT license, English messages only.
- Only Minecraft 26.4.1 is targeted.
- Linux is the tested server OS; a WASM build should also run elsewhere, untested.
- The newest Calcite and Calx nightly are fine for development; document the minimum versions the release needs.

## 13. Completion and verification

When you believe the work is done:

1. **Open a pull request** from your branch to `main` on GitHub.
2. **Turn on autofix for that pull request** if your environment supports it, so CI failures and the owner's comments reach you. If it can't be enabled, say so in the final report.
3. **Start a verification sub-agent with minimal context.** Give it only this, plus the path `docs/SPEC.md`: "Earshot is a Calcite Minecraft server plugin implementing the server side of Simple Voice Chat. It lets unmodified client mods use voice chat on Calcite servers." No conversation, no summary of your work, no hints.
4. **The sub-agent** reads the whole spec, checks every requirement against the code and tests, runs what it can, and returns a table of only important findings that are **missing** or **implemented differently**. Columns: requirement (with section), status, what it found instead. It leaves out trivia and differences that are justified in the docs or code and that it finds acceptable. If nothing important is wrong, the table is empty.
5. **Fix** everything in the table so the spec is met 100%, and push to the same pull request.
6. **Repeat** with a new sub-agent, again with minimal context, until the table is empty. If a gap truly can't be closed, or a difference is the better choice, document why. If the same item returns after three rounds, stop and report it.
7. **Report** the pull request link, whether autofix is on, the number of verification rounds, the load test results, what randomness source you used, and any justified deviations.
