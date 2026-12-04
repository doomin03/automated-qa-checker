package studio.qachecker.emulatorvoice;

import android.app.Instrumentation;
import android.content.res.AssetManager;
import android.os.Bundle;
import android.os.SystemClock;
import android.util.Base64;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import com.google.protobuf.CodedOutputStream;
import io.grpc.CallOptions;
import io.grpc.ClientCall;
import io.grpc.ManagedChannel;
import io.grpc.Metadata;
import io.grpc.MethodDescriptor;
import io.grpc.Status;
import io.grpc.okhttp.OkHttpChannelBuilder;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.json.*;
import org.junit.Test;
import org.junit.runner.RunWith;

/** The SDK grants this instrumentation session a single RPC on the selected AVD. */
@RunWith(AndroidJUnit4.class)
public class VoiceInputTest {
    private static final String METHOD = "android.emulation.control.EmulatorController/injectAudio";
    private static final MethodDescriptor.Marshaller<byte[]> BYTES = new MethodDescriptor.Marshaller<byte[]>() {
        public InputStream stream(byte[] value) { return new ByteArrayInputStream(value); }
        public byte[] parse(InputStream input) { return new byte[0]; } // google.protobuf.Empty
    };
    private final Instrumentation kit = InstrumentationRegistry.getInstrumentation();

    private static void require(boolean ok, String code) {
        if (!ok) throw new AssertionError("CHECKER_VOICE_" + code);
    }

    private static byte[] read(InputStream input, int limit) throws IOException {
        try (InputStream in = input; ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[8192];
            int n;
            while ((n = in.read(buffer)) != -1) {
                require(out.size() + n <= limit, "SIZE");
                out.write(buffer, 0, n);
            }
            return out.toByteArray();
        }
    }

    private static int pulseCount(File dir) {
        // Only the selected AVD's host monitor can grant another short interval.
        // Guest uptime avoids clock skew across Windows and Android.
        String[] names = dir.list((parent, name) -> name.startsWith("checker-pulse-"));
        return names == null ? 0 : names.length;
    }

    private static byte[] packet(int rate, int channels, byte[] pcm, int offset, int length)
            throws IOException {
        ByteArrayOutputStream fmt = new ByteArrayOutputStream();
        CodedOutputStream f = CodedOutputStream.newInstance(fmt);
        f.writeUInt64(1, rate);
        f.writeEnum(2, channels - 1); // Mono = 0, Stereo = 1
        f.writeEnum(3, 1); // AUD_FMT_S16, little endian
        f.flush();
        ByteArrayOutputStream data = new ByteArrayOutputStream();
        CodedOutputStream p = CodedOutputStream.newInstance(data);
        p.writeByteArray(1, fmt.toByteArray());
        p.writeUInt64(2, System.currentTimeMillis() * 1000);
        p.writeByteArray(3, Arrays.copyOfRange(pcm, offset, offset + length));
        p.flush();
        return data.toByteArray();
    }

    @Test public void sendProjectFixture() throws Exception {
        Bundle args = InstrumentationRegistry.getArguments();
        String token = args.getString("grpc.token", "");
        String[] parts = token.split("\\.");
        require(parts.length == 3 && parts[1].length() < 16384, "AUTH");
        JSONObject grant = new JSONObject(new String(Base64.decode(parts[1],
                Base64.URL_SAFE | Base64.NO_WRAP | Base64.NO_PADDING), StandardCharsets.UTF_8));
        JSONArray audiences = grant.optJSONArray("aud");
        boolean audioOnly = audiences != null
                ? audiences.length() == 1 && ("/" + METHOD).equals(audiences.optString(0))
                : ("/" + METHOD).equals(grant.opt("aud"));
        require("gradle-utp-emulator-control".equals(grant.optString("iss")) &&
                grant.optLong("exp") > System.currentTimeMillis() / 1000 &&
                audioOnly, "AUTH");
        int port = Integer.parseInt(args.getString("grpc.port", "0"));
        require(port > 0 && port < 65536, "AUTH");

        AssetManager assets = kit.getContext().getAssets();
        JSONObject plan = new JSONObject(new String(read(assets.open("request.json"), 8192), StandardCharsets.UTF_8));
        int rate = plan.getInt("rate"), channels = plan.getInt("channels");
        require(rate >= 8000 && rate <= 48000 && (channels == 1 || channels == 2), "FORMAT");
        byte[] pcm = read(assets.open("fixture.pcm"), rate * channels * 2 * 60);
        require(pcm.length > 0 && pcm.length % (channels * 2) == 0, "FORMAT");
        int lengthMs = (int) Math.ceil(pcm.length * 1000.0 / (rate * channels * 2));
        File dir = kit.getTargetContext().getFilesDir();
        File ready = new File(dir, "checker-ready"), stop = new File(dir, "checker-stop");
        File ownerLost = new File(dir, "checker-owner-lost");
        // The fixed guest alias reaches the selected emulator host's loopback only.
        ManagedChannel channel = OkHttpChannelBuilder.forAddress("10.0.2.2", port).usePlaintext().build();
        MethodDescriptor<byte[],byte[]> method = MethodDescriptor.<byte[],byte[]>newBuilder()
                .setType(MethodDescriptor.MethodType.CLIENT_STREAMING).setFullMethodName(METHOD)
                .setRequestMarshaller(BYTES).setResponseMarshaller(BYTES).build();
        ClientCall<byte[],byte[]> call = null;
        try {
            // Warm the transport before declaring readiness. No RPC or fixture
            // bytes are sent until the selected app begins recording.
            channel.getState(true);
            require(ready.createNewFile(), "READY");
            long waitEnd = SystemClock.elapsedRealtime() + 90000;
            int pulses;
            while ((pulses = pulseCount(dir)) == 0 && SystemClock.elapsedRealtime() < waitEnd) {
                require(!stop.exists(), "CANCELLED");
                SystemClock.sleep(20);
            }
            require(pulses > 0, "WAIT");
            long renewed = SystemClock.elapsedRealtime();
            call = channel.newCall(method, CallOptions.DEFAULT
                    .withDeadlineAfter(lengthMs + 7000, TimeUnit.MILLISECONDS));
            Metadata headers = new Metadata();
            headers.put(Metadata.Key.of("authorization", Metadata.ASCII_STRING_MARSHALLER), "Bearer " + token);
            CountDownLatch done = new CountDownLatch(1);
            AtomicReference<Status> result = new AtomicReference<>();
            call.start(new ClientCall.Listener<byte[]>() {
                @Override public void onClose(Status status, Metadata trailers) {
                    result.set(status); done.countDown();
                }
            }, headers);
            call.request(1);
            int chunk = Math.max(1, rate / 50) * channels * 2;
            long start = SystemClock.elapsedRealtime();
            for (int at = 0; at < pcm.length; at += chunk) {
                long checkStart = SystemClock.elapsedRealtime();
                while (true) {
                    require(!stop.exists(), "CANCELLED");
                    require(!ownerLost.exists(), "RECORDING_LOST");
                    int current = pulseCount(dir);
                    long now = SystemClock.elapsedRealtime();
                    if (current > pulses) { pulses = current; renewed = now; }
                    if (now - renewed < 650) break;
                    require(now - renewed < 3000, "HEARTBEAT");
                    SystemClock.sleep(15);
                }
                start += SystemClock.elapsedRealtime() - checkStart;
                Status early = result.get();
                if (early != null) require(false, "RPC_" + early.getCode().name());
                call.sendMessage(packet(rate, channels, pcm, at, Math.min(chunk, pcm.length - at)));
                if (at == 0) require(new File(dir, "checker-injecting").createNewFile(), "RECEIPT");
                long next = start + Math.min(pcm.length, at + chunk) * 1000L / (rate * channels * 2);
                if (next > SystemClock.elapsedRealtime()) SystemClock.sleep(next - SystemClock.elapsedRealtime());
            }
            call.halfClose();
            require(done.await(5, TimeUnit.SECONDS) && result.get() != null, "RPC");
            require(result.get().isOk(), "RPC_" + result.get().getCode().name());
            require(new File(dir, "checker-delivered").createNewFile(), "RECEIPT");
        } finally {
            if (call != null) call.cancel("Fixture finished", null);
            channel.shutdownNow();
            channel.awaitTermination(3, TimeUnit.SECONDS);
            ready.delete();
        }
    }
}
