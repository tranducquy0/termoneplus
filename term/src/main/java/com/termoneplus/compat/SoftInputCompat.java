/*
 * Copyright (C) 2022-2026 Roumen Petrov.  All rights reserved.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package com.termoneplus.compat;

import android.content.Context;
import android.graphics.Rect;
import android.os.Build;
import android.util.DisplayMetrics;
import android.view.View;
import android.view.inputmethod.InputMethodManager;

import androidx.annotation.RequiresApi;


public class SoftInputCompat {

    public static void toggle(View view) {
        // check if current terminal view object is missing
        if (view == null) return;

        Context context = view.getContext();
        InputMethodManager imm = (InputMethodManager)
                context.getSystemService(Context.INPUT_METHOD_SERVICE);

        // TODO: to use only API 31-33 compatible code
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S /*API level 31*/)
            Compat31.toggle(view, imm);
        else
            Compat3.toggle(imm);
    }

    private static void hide(InputMethodManager imm, View view) {
        view.post(() -> imm.hideSoftInputFromWindow(view.getWindowToken(), 0));
    }

    private static boolean isVisible(View view) {
        View root = view.getRootView();

        Rect r = new Rect();
        root.getWindowVisibleDisplayFrame(r);
        /* "root view" height - status bar height (r.top) - visible frame height (r.bottom - r.top) */
        int delta = root.getBottom() - r.bottom;

        /* threshold size: dp to pixels, multiply with display density */
        DisplayMetrics metrics = root.getResources().getDisplayMetrics();
        /* 128dp = 32dp * 4, minimum button height 32dp and generic 4 rows soft keyboard */
        return delta > 128 /*threshold*/ * metrics.density;
    }


    @RequiresApi(37)
    private static class Compat37 {
        private static void show(InputMethodManager imm, View view) {
            imm.showSoftInput(view, 0);
        }
    }

    @RequiresApi(33)
    private static class Compat33 {
        @SuppressWarnings({"deprecation", "RedundantSuppression"})
        private static void show(InputMethodManager imm, View view) {
            // SHOW_IMPLICIT was deprecated in API level 37.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.CINNAMON_BUN /*API level 37*/) {
                Compat37.show(imm, view);
                return;
            }
            imm.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT);
        }
    }

    @RequiresApi(31)
    private static class Compat31 {
        private static void toggle(View view, InputMethodManager imm) {
            if (isVisible(view)) {
                hide(imm, view);
                return;
            }
            if (!view.requestFocus())
                return;
            show(imm, view);
        }

        @SuppressWarnings({"deprecation", "RedundantSuppression"})
        private static void show(InputMethodManager imm, View view) {
            // SHOW_FORCED flag was deprecated in API level 33.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU /*API level 33*/) {
                Compat33.show(imm, view);
                return;
            }
            imm.showSoftInput(view, InputMethodManager.SHOW_FORCED);
        }
    }

    private static class Compat3 {
        @SuppressWarnings({"deprecation", "RedundantSuppression"})
        private static void toggle(InputMethodManager imm) {
            // Toggle method was deprecated in API level 31.
            imm.toggleSoftInput(InputMethodManager.SHOW_FORCED, 0);
        }
    }
}
