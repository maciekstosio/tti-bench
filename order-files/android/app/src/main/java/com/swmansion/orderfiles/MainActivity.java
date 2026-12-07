package com.swmansion.orderfiles;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;

public class MainActivity extends Activity {
    static { System.loadLibrary("orderfiles"); }

    private native boolean runStartup(String cacheDir);

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);

        // The app's external files directory is readable with a plain adb pull,
        // so the profile comes off the device without a debuggable build.
        java.io.File dir = getExternalFilesDir(null);
        boolean written = runStartup((dir != null ? dir : getCacheDir()).getAbsolutePath());
        Log.i("orderfiles", "profile written: " + written);

        // Visible confirmation, so a run that recorded nothing is obvious.
        TextView label = new TextView(this);
        label.setText(written ? "PROFILE WRITTEN" : "no profile (not an instrumented build)");
        label.setTextColor(Color.WHITE);
        label.setTextSize(20);
        label.setPadding(48, 48, 48, 48);
        label.setBackgroundColor(written ? Color.rgb(26, 140, 64) : Color.rgb(120, 120, 120));
        setContentView(label);
    }
}
