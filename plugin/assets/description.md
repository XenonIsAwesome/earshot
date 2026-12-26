# Earshot

Voice chat for Calcite servers. Players who have the [Simple Voice Chat](https://modrinth.com/plugin/simple-voice-chat) mod installed connect to your server and talk, the way they would on a Java server with its plugin.

**Earshot is unofficial. It isn't made by, endorsed by or affiliated with the author of Simple Voice Chat.** It's its own implementation of the server side of the protocol.

**Players need the Simple Voice Chat mod** (2.7.x; for 2.6.x, such as the current 26.4.1 release, set `backwards_compatibility = true` in the config). Players without it can play as usual, unless you turn `force_voice_chat` on.

## What works

- Proximity voice and whispering
- Groups: normal, open and isolated, with passwords
- Muted and disabled icons, and the permissions that force them
- Hearing spectators, if you want to
- `/voicechat` commands, including a connection test for operators
- The server list voice ping, and optionally older versions of the mod

## Before you install

- Voice uses a UDP port of its own (24454 by default). Open and forward it as you would the game port, but for UDP.
- This is a native plugin for Linux x64.
- With `require-trusted-plugins=true`, grant `udp_listen` in `plugins/capabilities.toml`; the README shows how.

Setup, configuration and limits are in the [README](https://github.com/XenonIsAwesome/earshot#readme).
