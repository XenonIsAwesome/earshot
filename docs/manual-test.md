# Checks with real microphones

The automated tests use a generated tone. These need two people, or two computers, and ears.

Setup: a Calcite 26.4.1 server with Earshot, two clients with Fabric and Simple Voice Chat. With
2.6.x set `backwards_compatibility = true` and reload.

- [ ] Both connect: no "not connected" icon, and no error in either log.
- [ ] Speech is clear and in sync, and comes from the right direction as you walk round each other.
- [ ] It fades with distance and stops past 48 blocks.
- [ ] A whisper is quieter and stops past 24 blocks.
- [ ] Not heard across dimensions.
- [ ] Muting and disabling voice shows the right icon to the other player.
- [ ] Create a group of each type (normal, open, isolated), with and without a password, and check
      who hears whom, inside and outside it.
- [ ] `/voicechat invite`, clicking the invitation, `join` and `leave`.
- [ ] `/voicechat test <player>` reports low loss and delay.
- [ ] With `spectator_interaction`, a spectator is heard; with `spectator_player_possession`, a
      spectator looking through your eyes is heard by you.
- [ ] Take away `voicechat.speak`, then `voicechat.listen`: the player is shown muted, then disabled.
- [ ] `/plugin reload earshot` while talking: voice comes back without rejoining.
- [ ] Over the internet, not only the local network, with the UDP port forwarded.
