package app.deterministic.todo.deterministic_todo;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.IntentSender;

import com.google.android.gms.auth.api.identity.AuthorizationRequest;
import com.google.android.gms.auth.api.identity.AuthorizationResult;
import com.google.android.gms.auth.api.identity.Identity;
import com.google.android.gms.common.api.ApiException;
import com.google.android.gms.common.api.Scope;

import java.util.List;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

/**
 * Google's own consent for replying from Gmail and for updating DASHBOARD AZIONI
 * (docs/architecture/EMAIL_TASKS.md). Called only by the buttons
 * that do it, or silently for what they asked while offline. The short-lived token goes back to Dart and
 * is never stored or logged; Google Play services keeps the consent.
 */
public final class GmailAccessChannel {
    private static final int REQUEST = 7411;
    /** Send the reply, then mark its conversation as read: Google has no narrower pair. */
    private static final String SCOPE = "https://www.googleapis.com/auth/gmail.modify";
    /** Cell updates; the app itself writes to that one sheet only. */
    private static final String SHEETS = "https://www.googleapis.com/auth/spreadsheets";
    private static MethodChannel.Result pending;

    private GmailAccessChannel() {}

    public static void register(Activity activity, FlutterEngine engine) {
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),
            "app.deterministic.todo/gmail_access").setMethodCallHandler((call, result) -> {
                if (!call.method.equals("authorize")) { result.notImplemented(); return; }
                if ("sheets-silent".equals(call.arguments)) { silent(activity, result); return; }
                answer(null); // A consent page left open counts as refused.
                pending = result;
                AuthorizationRequest request = AuthorizationRequest.builder()
                    .setRequestedScopes(List.of(new Scope(
                        "sheets".equals(call.arguments) ? SHEETS : SCOPE))).build();
                Identity.getAuthorizationClient(activity).authorize(request)
                    .addOnSuccessListener(value -> accept(activity, value))
                    .addOnFailureListener(error -> answer(null));
            });
    }

    /** For what waited for the network: never a page, never touches one left open. */
    private static void silent(Activity activity, MethodChannel.Result result) {
        AuthorizationRequest request = AuthorizationRequest.builder()
            .setRequestedScopes(List.of(new Scope(SHEETS))).build();
        Identity.getAuthorizationClient(activity).authorize(request)
            .addOnSuccessListener(value ->
                result.success(value.hasResolution() ? null : value.getAccessToken()))
            .addOnFailureListener(error -> result.success(null));
    }

    private static void accept(Activity activity, AuthorizationResult value) {
        PendingIntent consent = value.getPendingIntent();
        if (!value.hasResolution() || consent == null) { answer(value.getAccessToken()); return; }
        try {
            activity.startIntentSenderForResult(consent.getIntentSender(), REQUEST, null, 0, 0, 0);
        } catch (IntentSender.SendIntentException error) {
            answer(null);
        }
    }

    /** True when the result belonged to the consent page. */
    public static boolean onActivityResult(Activity activity, int request, Intent data) {
        if (request != REQUEST) return false;
        try {
            answer(Identity.getAuthorizationClient(activity)
                .getAuthorizationResultFromIntent(data).getAccessToken());
        } catch (ApiException error) {
            answer(null);
        }
        return true;
    }

    private static void answer(String token) {
        MethodChannel.Result result = pending;
        pending = null;
        if (result != null) result.success(token);
    }
}
