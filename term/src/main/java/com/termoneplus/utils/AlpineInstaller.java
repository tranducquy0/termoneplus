/*
 * Copyright (C) 2026 tranducquy0 and Codex (u).  All rights reserved.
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

package com.termoneplus.utils;

import android.content.Context;
import android.os.Build;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public final class AlpineInstaller {
    private static final String RELEASES_URL =
            "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/";

    private AlpineInstaller() { }

    public static synchronized File install(Context context) throws Exception {
        String arch = alpineArch();
        if (arch == null) throw new Exception("Unsupported device architecture");

        File appData = context.getFilesDir().getParentFile();
        File destination = new File(appData, "alpine");
        if (destination.exists()) throw new Exception("Alpine is already installed at " + destination);

        File staging = new File(appData, ".alpine-install-" + System.currentTimeMillis());
        File archive = new File(context.getCacheDir(), "alpine-minirootfs.tar.gz");
        if (!staging.mkdir()) throw new Exception("Could not create install directory");

        try {
            String filename = latestArchive(arch);
            String baseUrl = RELEASES_URL + arch + "/" + filename;
            download(baseUrl, archive);
            String expectedHash = readSha256(baseUrl + ".sha256");
            if (!expectedHash.equals(sha256(archive))) {
                throw new Exception("Alpine archive SHA-256 check failed");
            }

            Process process = new ProcessBuilder("/system/bin/toybox", "tar", "-xzf",
                    archive.getAbsolutePath(), "-C", staging.getAbsolutePath())
                    .redirectErrorStream(true).start();
            byte[] output = new byte[4096];
            while (process.getInputStream().read(output) != -1) { /* drain output */ }
            if (process.waitFor() != 0) throw new Exception("Could not extract Alpine archive");
            if (!staging.renameTo(destination)) throw new Exception("Could not finalize Alpine install");
            return destination;
        } finally {
            archive.delete();
            deleteTree(staging);
        }
    }

    private static String alpineArch() {
        String abi = Build.CPU_ABI;
        if ("arm64-v8a".equals(abi)) return "aarch64";
        if ("armeabi-v7a".equals(abi)) return "armv7";
        if ("x86_64".equals(abi)) return "x86_64";
        if ("x86".equals(abi)) return "x86";
        return null;
    }

    private static String latestArchive(String arch) throws Exception {
        String listing = readText(RELEASES_URL + arch + "/");
        Pattern pattern = Pattern.compile("alpine-minirootfs-(\\d+)\\.(\\d+)\\.(\\d+)-"
                + Pattern.quote(arch) + "\\.tar\\.gz");
        Matcher matcher = pattern.matcher(listing);
        String latest = null;
        int[] latestVersion = { -1, -1, -1 };
        while (matcher.find()) {
            int[] version = { Integer.parseInt(matcher.group(1)),
                    Integer.parseInt(matcher.group(2)), Integer.parseInt(matcher.group(3)) };
            if (compareVersion(version, latestVersion) > 0) {
                latestVersion = version;
                latest = matcher.group();
            }
        }
        if (latest == null) throw new Exception("No stable Alpine minirootfs found for " + arch);
        return latest;
    }

    private static int compareVersion(int[] left, int[] right) {
        for (int i = 0; i < left.length; i++) {
            if (left[i] != right[i]) return Integer.compare(left[i], right[i]);
        }
        return 0;
    }

    private static String readSha256(String url) throws Exception {
        Matcher matcher = Pattern.compile("^([0-9a-fA-F]{64})\\b").matcher(readText(url).trim());
        if (!matcher.find()) throw new Exception("Could not read Alpine SHA-256 file");
        return matcher.group(1).toLowerCase();
    }

    private static String sha256(File file) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[32768];
        try (InputStream input = new FileInputStream(file)) {
            int count;
            while ((count = input.read(buffer)) != -1) digest.update(buffer, 0, count);
        }
        StringBuilder result = new StringBuilder(64);
        for (byte value : digest.digest()) result.append(String.format("%02x", value & 0xff));
        return result.toString();
    }

    private static void download(String url, File target) throws Exception {
        HttpURLConnection connection = open(url);
        try (InputStream input = connection.getInputStream();
             FileOutputStream output = new FileOutputStream(target)) {
            byte[] buffer = new byte[32768];
            int count;
            while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
        } finally {
            connection.disconnect();
        }
    }

    private static String readText(String url) throws Exception {
        HttpURLConnection connection = open(url);
        StringBuilder text = new StringBuilder();
        try (BufferedReader reader = new BufferedReader(
                new InputStreamReader(connection.getInputStream(), "UTF-8"))) {
            String line;
            while ((line = reader.readLine()) != null) text.append(line).append('\n');
        } finally {
            connection.disconnect();
        }
        return text.toString();
    }

    private static HttpURLConnection open(String address) throws Exception {
        HttpURLConnection connection = (HttpURLConnection) new URL(address).openConnection();
        connection.setConnectTimeout(15000);
        connection.setReadTimeout(30000);
        connection.setInstanceFollowRedirects(true);
        connection.setRequestProperty("User-Agent", "TermOnePlus");
        return connection;
    }

    private static void deleteTree(File file) {
        if (!file.exists()) return;
        try {
            File parent = file.getParentFile();
            String expectedPath = new File(parent.getCanonicalPath(), file.getName()).getPath();
            if (!file.getCanonicalPath().equals(expectedPath)) {
                file.delete();
                return;
            }
        } catch (Exception ignore) {
            file.delete();
            return;
        }
        File[] children = file.listFiles();
        if (children != null) for (File child : children) deleteTree(child);
        file.delete();
    }
}
