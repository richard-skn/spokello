package app.whisperless.android;

import java.util.Iterator;
import org.json.JSONException;
import org.json.JSONObject;

final class Transcript {
    static String parse(String body, Provider provider, String model) throws JSONException {
        JSONObject response = new JSONObject(body);
        if (!provider.models.contains(model) || !response.isNull("error")
                || (!response.isNull("finish_reason") && !response.getString("finish_reason").equals("stop"))) {
            throw new JSONException("Incomplete");
        }
        for (String name : new String[]{"model", "model_id"}) {
            if (!response.isNull(name) && !provider.matches(model, response.getString(name))) {
                throw new JSONException("Model");
            }
        }
        Object text = response.opt("text");
        if (provider == Provider.DEEPGRAM) {
            JSONObject metadata = response.optJSONObject("metadata");
            if (metadata != null && metadata.has("model_info")) {
                JSONObject info = metadata.getJSONObject("model_info");
                for (Iterator<String> keys = info.keys(); keys.hasNext();) {
                    if (!model.equals(info.getJSONObject(keys.next()).getString("arch"))) {
                        throw new JSONException("Model");
                    }
                }
            }
            text = response.getJSONObject("results").getJSONArray("channels").getJSONObject(0)
                    .getJSONArray("alternatives").getJSONObject(0).opt("transcript");
        }
        if (!(text instanceof String) || ((String) text).trim().isEmpty()) {
            throw new JSONException("Text");
        }
        return ((String) text).trim();
    }
}
