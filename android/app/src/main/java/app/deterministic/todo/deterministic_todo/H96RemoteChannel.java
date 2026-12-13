package app.deterministic.todo.deterministic_todo;

import android.app.Activity;

import java.util.HashMap;
import java.util.Map;

import app.deterministic.todo.h96remote.H96RemoteController;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

/**
 * Thin bridge to the isolated H96 Remote module (docs/architecture/H96_REMOTE.md).
 * The controller is created on first use, so the feature costs nothing at app start.
 * To remove the feature delete this file, its register line in each MainActivity and the module.
 */
public final class H96RemoteChannel {
    private H96RemoteChannel() {}

    public static void register(Activity activity, FlutterEngine engine) {
        MethodChannel channel = new MethodChannel(
            engine.getDartExecutor().getBinaryMessenger(), "app.deterministic.todo/h96_remote");
        H96RemoteController[] controller = new H96RemoteController[1];
        channel.setMethodCallHandler((call, result) -> {
            if (controller[0] == null) {
                controller[0] = new H96RemoteController(activity, new H96RemoteController.Events() {
                    @Override public void onState(String state, String failure) {
                        channel.invokeMethod("state", map("state", state, "failure", failure));
                    }

                    @Override public void onVolume(int level, int max, boolean muted) {
                        channel.invokeMethod("volume", map("level", level, "max", max, "muted", muted));
                    }

                    @Override public void onLatency(long millis) {
                        channel.invokeMethod("latency", map("millis", millis));
                    }
                });
            }
            H96RemoteController remote = controller[0];
            switch (call.method) {
                case "status" -> result.success(remote.status());
                case "discover" -> remote.discover(reply(result));
                case "startPairing" -> remote.startPairing(call.argument("host"), call.argument("name"), reply(result));
                case "finishPairing" -> remote.finishPairing(call.argument("code"), reply(result));
                case "cancelPairing" -> { remote.cancelPairing(); result.success(null); }
                case "connect" -> { remote.connect(); result.success(null); }
                case "disconnect" -> { remote.disconnect(); result.success(null); }
                case "send" -> result.success(remote.send(call.argument("command")));
                case "hold" -> result.success(remote.hold(call.argument("command"),
                    Boolean.TRUE.equals(call.argument("start"))));
                case "launch" -> result.success(remote.launch(call.argument("app")));
                case "sendText" -> result.success(remote.sendText(call.argument("text")));
                case "lightState" -> remote.lightState(reply(result));
                case "lightDiscover" -> remote.lightDiscover(reply(result));
                case "lightChoose" -> {
                    remote.lightChoose(call.argument("host"), call.argument("mac"));
                    result.success(null);
                }
                case "openWizApp" -> result.success(remote.openWizApp(activity));
                case "lightForget" -> { remote.lightForget(); result.success(null); }
                case "lightCommand" -> {
                    Map<String, Object> args = call.arguments();
                    remote.lightCommand((String) args.get("kind"), args, reply(result));
                }
                case "forget" -> { remote.forget(); result.success(null); }
                default -> result.notImplemented();
            }
        });
    }

    /** Key/value pairs as a channel map. */
    private static Map<String, Object> map(Object... pairs) {
        Map<String, Object> value = new HashMap<>();
        for (int i = 0; i < pairs.length; i += 2) value.put((String) pairs[i], pairs[i + 1]);
        return value;
    }

    /** The controller's answer, sent back over the channel; an error keeps its code. */
    private static <T> H96RemoteController.Result<T> reply(MethodChannel.Result result) {
        return new H96RemoteController.Result<T>() {
            @Override public void ok(T value) { result.success(value); }
            @Override public void error(String code) { result.error(code, code, null); }
        };
    }
}
