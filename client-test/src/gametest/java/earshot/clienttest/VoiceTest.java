package earshot.clienttest;

import java.util.UUID;
import java.util.function.Predicate;

import de.maxhenkel.voicechat.api.Group;
import de.maxhenkel.voicechat.net.ClientServerNetManager;
import de.maxhenkel.voicechat.net.CreateGroupPacket;
import de.maxhenkel.voicechat.net.JoinGroupPacket;
import de.maxhenkel.voicechat.voice.client.ClientManager;
import de.maxhenkel.voicechat.voice.client.ClientVoicechat;
import de.maxhenkel.voicechat.voice.common.ClientGroup;
import de.maxhenkel.voicechat.voice.common.PlayerState;

import net.fabricmc.fabric.api.client.gametest.v1.FabricClientGameTest;
import net.fabricmc.fabric.api.client.gametest.v1.context.ClientGameTestContext;

import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.screens.ConnectScreen;
import net.minecraft.client.gui.screens.TitleScreen;
import net.minecraft.client.multiplayer.ServerData;
import net.minecraft.client.multiplayer.resolver.ServerAddress;
import net.minecraft.network.chat.Component;

/**
 * Two of these run at once, as players A and B (the {@code earshot.role} property). Each joins the
 * server, and they check that the real mod connects, that they see each other, that each hears the
 * other through a virtual microphone, and that a group made by A is seen and joined by B.
 */
public class VoiceTest implements FabricClientGameTest {
    private static final int TICKS = 20 * 240;
    private static final String GROUP = "Earshot test";
    private static final String PASSWORD = "secret";

    @Override
    public void runTest(ClientGameTestContext context) {
        String role = System.getProperty("earshot.role", "A");
        String server = System.getProperty("earshot.server", "127.0.0.1:25996");
        String other = role.equals("A") ? "PlayerB" : "PlayerA";

        context.runOnClient(client -> {
            ServerData data = new ServerData("Earshot", server, ServerData.Type.OTHER);
            ConnectScreen.startConnecting(new TitleScreen(), client, ServerAddress.parseString(server), data, false, null);
        });
        await(context, "joining the server", client -> client.player != null && client.level != null);

        await(context, "a voice connection", client -> {
            ClientVoicechat voice = ClientManager.getClient();
            return voice != null && voice.getConnection() != null && voice.getConnection().isInitialized();
        });
        log("connected");

        await(context, "the other player's voice connection", client -> stateOf(other) != null && !stateOf(other).isDisconnected());
        log("sees " + other + " connected");

        // Audio: the virtual microphone plays a tone, so both clients send, and each must receive
        // the other's.
        await(context, "audio from " + other, client -> {
            ClientVoicechat voice = ClientManager.getClient();
            PlayerState state = stateOf(other);
            return voice != null && state != null && voice.getTalkCache().isTalking(state.getUuid());
        });
        log("hears " + other);

        if (role.equals("A")) {
            // An open group, so the other player goes on hearing this one if it's still waiting to.
            context.runOnClient(client -> ClientServerNetManager.sendToServer(new CreateGroupPacket(GROUP, PASSWORD, Group.Type.OPEN)));
            await(context, "being in the group", client -> ClientManager.getPlayerStateManager().getGroupID() != null);
            await(context, other + " in the group", client -> {
                PlayerState state = stateOf(other);
                return state != null && ClientManager.getPlayerStateManager().getGroupID().equals(state.getGroup());
            });
        } else {
            await(context, "A's group", client -> group() != null);
            context.runOnClient(client -> ClientServerNetManager.sendToServer(new JoinGroupPacket(group().getId(), PASSWORD)));
            await(context, "being in A's group", client -> group().getId().equals(ClientManager.getPlayerStateManager().getGroupID()));
        }
        log("group works");
        // Give the other client time to see it too before this one leaves.
        context.waitTicks(20 * 10);
        context.runOnClient(client -> client.disconnectFromWorld(Component.literal("Test finished")));
        await(context, "leaving the server", client -> client.level == null);
        // A game test has to end where it began.
        context.setScreen(TitleScreen::new);
    }

    private static ClientGroup group() {
        for (ClientGroup group : ClientManager.getGroupManager().getGroups()) {
            if (group.getName().equals(GROUP)) {
                return group;
            }
        }
        return null;
    }

    private static PlayerState stateOf(String name) {
        for (PlayerState state : ClientManager.getPlayerStateManager().getPlayerStates(false)) {
            if (state.getName().equals(name)) {
                return state;
            }
        }
        return null;
    }

    private static void await(ClientGameTestContext context, String what, Predicate<Minecraft> done) {
        log("waiting for " + what);
        try {
            context.waitFor(done::test, TICKS);
        } catch (AssertionError e) {
            throw new AssertionError("Timed out waiting for " + what, e);
        }
    }

    private static void log(String what) {
        System.out.println("[earshot-test] " + System.getProperty("earshot.role", "A") + " " + what);
    }
}
