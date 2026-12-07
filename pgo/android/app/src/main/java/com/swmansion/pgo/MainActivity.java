package com.swmansion.pgo;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;

public class MainActivity extends Activity {
    static { System.loadLibrary("pgoworkload"); }

    private native boolean runWorkload(String outDir, int iterations);

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);

        // The app's external files directory is readable with a plain adb pull,
        // so the profile comes off the device without a debuggable build.
        java.io.File dir = getExternalFilesDir(null);
        String path = (dir != null ? dir : getCacheDir()).getAbsolutePath();

        long started = System.nanoTime();
        boolean written = runWorkload(path, 200000);
        long millis = (System.nanoTime() - started) / 1000000;
        Log.i("pgo", "workload took " + millis + " ms, profile written: " + written);

        TextView label = new TextView(this);
        label.setText((written ? "PROFILE WRITTEN" : "no profile (not an instrumented build)")
                + "\nworkload: " + millis + " ms");
        label.setTextColor(Color.WHITE);
        label.setTextSize(20);
        label.setPadding(48, 48, 48, 48);
        label.setBackgroundColor(written ? Color.rgb(26, 140, 64) : Color.rgb(70, 70, 90));
        setContentView(label);
    }
}
