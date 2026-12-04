#!/bin/bash
# Generates the Fabric mod project into ./proj
set -e
mkdir -p proj/src/main/java/com/framegen/mixin proj/src/main/resources
cd proj

cat > settings.gradle <<'EOF'
pluginManagement {
    repositories {
        maven { name = 'Fabric'; url = 'https://maven.fabricmc.net/' }
        mavenCentral()
        gradlePluginPortal()
    }
}
rootProject.name = 'framegen'
EOF

cat > gradle.properties <<'EOF'
org.gradle.jvmargs=-Xmx2G
minecraft_version=1.21.11
yarn_mappings=1.21.11+build.1
loader_version=0.18.1
fabric_version=0.141.1+1.21.11
modmenu_version=17.0.1-beta.1
mod_version=0.1.0
maven_group=com.framegen
archives_base_name=framegen
EOF

cat > build.gradle <<'EOF'
plugins {
    id 'fabric-loom' version '1.14-SNAPSHOT'
}
version = project.mod_version
group = project.maven_group
base { archivesName = project.archives_base_name }
repositories {
    maven { name = 'Terraformers'; url = 'https://maven.terraformersmc.com/' }
}
dependencies {
    minecraft "com.mojang:minecraft:${project.minecraft_version}"
    mappings "net.fabricmc:yarn:${project.yarn_mappings}:v2"
    modImplementation "net.fabricmc:fabric-loader:${project.loader_version}"
    modImplementation "net.fabricmc.fabric-api:fabric-api:${project.fabric_version}"
    modCompileOnly "com.terraformersmc:modmenu:${project.modmenu_version}"
}
processResources {
    inputs.property "version", project.version
    filesMatching("fabric.mod.json") { expand "version": project.version }
}
tasks.withType(JavaCompile).configureEach { it.options.release = 21 }
java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}
EOF

cat > src/main/resources/fabric.mod.json <<'EOF'
{
  "schemaVersion": 1,
  "id": "framegen",
  "version": "${version}",
  "name": "FrameGen Test",
  "description": "Experimental frame interpolation: shows a blended frame between real frames.",
  "authors": ["you"],
  "license": "MIT",
  "environment": "client",
  "entrypoints": {
    "client": ["com.framegen.FrameGenClient"],
    "modmenu": ["com.framegen.FrameGenModMenu"]
  },
  "mixins": ["framegen.mixins.json"],
  "depends": {
    "fabricloader": ">=0.18.1",
    "minecraft": "~1.21.11",
    "java": ">=21",
    "fabric-api": "*"
  }
}
EOF

cat > src/main/resources/framegen.mixins.json <<'EOF'
{
  "required": true,
  "minVersion": "0.8",
  "package": "com.framegen.mixin",
  "compatibilityLevel": "JAVA_21",
  "client": ["WindowMixin"],
  "injectors": { "defaultRequire": 1 }
}
EOF

cat > src/main/java/com/framegen/mixin/WindowMixin.java <<'EOF'
package com.framegen.mixin;

import com.framegen.FrameGen;
import net.minecraft.client.util.Window;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;

@Mixin(Window.class)
public class WindowMixin {
    @Inject(method = "swapBuffers", at = @At("HEAD"))
    private void framegen$beforeSwap(CallbackInfo ci) {
        FrameGen.beforeSwap();
    }
}
EOF

cat > src/main/java/com/framegen/FrameGenClient.java <<'EOF'
package com.framegen;

import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.command.v2.ClientCommandManager;
import net.fabricmc.fabric.api.client.command.v2.ClientCommandRegistrationCallback;
import net.minecraft.text.Text;

public class FrameGenClient implements ClientModInitializer {
    @Override
    public void onInitializeClient() {
        FrameGenConfig.load();
        ClientCommandRegistrationCallback.EVENT.register((dispatcher, registryAccess) ->
            dispatcher.register(ClientCommandManager.literal("fg").executes(ctx -> {
                FrameGen.enabled = !FrameGen.enabled;
                FrameGenConfig.save();
                ctx.getSource().sendFeedback(Text.literal("FrameGen: " + (FrameGen.enabled ? "ON" : "OFF")));
                return 1;
            })));
    }
}
EOF

cat > src/main/java/com/framegen/FrameGenConfig.java <<'EOF'
package com.framegen;

import net.fabricmc.loader.api.FabricLoader;

import java.io.OutputStream;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Properties;

public final class FrameGenConfig {
    private FrameGenConfig() {}

    private static Path file() {
        return FabricLoader.getInstance().getConfigDir().resolve("framegen.properties");
    }

    public static void load() {
        Path f = file();
        if (!Files.exists(f)) return;
        try (InputStream in = Files.newInputStream(f)) {
            Properties p = new Properties();
            p.load(in);
            FrameGen.enabled = Boolean.parseBoolean(p.getProperty("enabled", "true"));
            FrameGen.blend = Float.parseFloat(p.getProperty("blend", "0.5"));
        } catch (Exception ignored) {
        }
    }

    public static void save() {
        try (OutputStream out = Files.newOutputStream(file())) {
            Properties p = new Properties();
            p.setProperty("enabled", Boolean.toString(FrameGen.enabled));
            p.setProperty("blend", Float.toString(FrameGen.blend));
            p.store(out, "FrameGen settings");
        } catch (Exception ignored) {
        }
    }
}
EOF

cat > src/main/java/com/framegen/FrameGenScreen.java <<'EOF'
package com.framegen;

import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.widget.ButtonWidget;
import net.minecraft.text.Text;

public class FrameGenScreen extends Screen {
    private static final float[] LEVELS = { 0.25f, 0.5f, 0.75f };
    private final Screen parent;

    public FrameGenScreen(Screen parent) {
        super(Text.literal("FrameGen"));
        this.parent = parent;
    }

    private static Text toggleText() {
        return Text.literal("Frame generation: " + (FrameGen.enabled ? "ON" : "OFF"));
    }

    private static Text blendText() {
        return Text.literal("Weight of new frame: " + Math.round(FrameGen.blend * 100) + "%");
    }

    @Override
    protected void init() {
        int x = this.width / 2 - 100;
        int y = this.height / 2 - 40;

        ButtonWidget title = ButtonWidget.builder(Text.literal("FrameGen Test"), b -> { })
            .dimensions(x, y - 30, 200, 20).build();
        title.active = false;
        this.addDrawableChild(title);

        this.addDrawableChild(ButtonWidget.builder(toggleText(), b -> {
            FrameGen.enabled = !FrameGen.enabled;
            b.setMessage(toggleText());
            FrameGenConfig.save();
        }).dimensions(x, y, 200, 20).build());

        this.addDrawableChild(ButtonWidget.builder(blendText(), b -> {
            int best = 0;
            for (int i = 0; i < LEVELS.length; i++) {
                if (Math.abs(LEVELS[i] - FrameGen.blend) < Math.abs(LEVELS[best] - FrameGen.blend)) best = i;
            }
            FrameGen.blend = LEVELS[(best + 1) % LEVELS.length];
            b.setMessage(blendText());
            FrameGenConfig.save();
        }).dimensions(x, y + 28, 200, 20).build());

        boolean inWorld = this.client != null && this.client.player != null;
        ButtonWidget test = ButtonWidget.builder(
            Text.literal(inWorld ? "Compare ON vs OFF (10s)" : "Compare test: join a world first"), b -> {
                FrameGen.startBenchmark();
                if (this.client != null) this.client.setScreen(null);
            }).dimensions(x, y + 56, 200, 20).build();
        test.active = inWorld;
        this.addDrawableChild(test);

        this.addDrawableChild(ButtonWidget.builder(Text.literal("Done"), b -> this.close())
            .dimensions(x, y + 84, 200, 20).build());
    }

    @Override
    public void close() {
        if (this.client != null) this.client.setScreen(parent);
    }
}
EOF

cat > src/main/java/com/framegen/FrameGenModMenu.java <<'EOF'
package com.framegen;

import com.terraformersmc.modmenu.api.ConfigScreenFactory;
import com.terraformersmc.modmenu.api.ModMenuApi;

public class FrameGenModMenu implements ModMenuApi {
    @Override
    public ConfigScreenFactory<?> getModConfigScreenFactory() {
        return FrameGenScreen::new;
    }
}
EOF

cat > src/main/java/com/framegen/FrameGen.java <<'EOF'
package com.framegen;

import org.lwjgl.glfw.GLFW;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL12;
import org.lwjgl.opengl.GL13;
import org.lwjgl.opengl.GL20;
import org.lwjgl.opengl.GL30;
import org.lwjgl.opengl.GL33;
import net.minecraft.client.MinecraftClient;
import net.minecraft.text.Text;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.nio.ByteBuffer;
import java.util.Locale;

/**
 * Each real frame is shown as TWO presented frames:
 *   1) a 50/50 blend of the previous and current real frame (the "generated" frame)
 *   2) the current real frame
 * Needs vsync ON so the two swaps pace the game down to half of the display rate.
 */
public final class FrameGen {
    private static final Logger LOG = LoggerFactory.getLogger("framegen");

    public static volatile boolean enabled = true;
    public static volatile float blend = 0.5f;
    private static boolean failed = false;
    private static boolean ready = false;
    private static boolean havePrev = false;

    private static int program, vao, locPrev, locCur, locT;
    private static int texPrev, texCur, texW, texH;

    private static final String VS =
        "#version 330 core\n" +
        "out vec2 uv;\n" +
        "void main() {\n" +
        "  vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));\n" +
        "  uv = p;\n" +
        "  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n" +
        "}\n";

    private static final String FS =
        "#version 330 core\n" +
        "in vec2 uv;\n" +
        "out vec4 outColor;\n" +
        "uniform sampler2D uPrev;\n" +
        "uniform sampler2D uCur;\n" +
        "uniform float uT;\n" +
        "void main() {\n" +
        "  vec3 a = texture(uPrev, uv).rgb;\n" +
        "  vec3 b = texture(uCur, uv).rgb;\n" +
        "  outColor = vec4(mix(a, b, uT), 1.0);\n" +
        "}\n";

    private FrameGen() {}

    public static void beforeSwap() {
        if (benchPhase != 0) benchFrame();
        if (!enabled || failed) {
            havePrev = false;
            return;
        }
        long win = GLFW.glfwGetCurrentContext();
        if (win == 0L) return;

        int[] fw = new int[1];
        int[] fh = new int[1];
        GLFW.glfwGetFramebufferSize(win, fw, fh);
        int w = fw[0];
        int h = fh[0];
        if (w <= 0 || h <= 0) return;

        State saved = State.save();
        try {
            if (!ready) init();
            if (w != texW || h != texH) {
                resize(w, h);
                havePrev = false;
            }

            copyScreenTo(texCur);

            if (havePrev) {
                draw(texPrev, texCur, blend, w, h);
                GLFW.glfwSwapBuffers(win);
                draw(texCur, texCur, 1.0f, w, h);
            }

            int t = texPrev;
            texPrev = texCur;
            texCur = t;
            havePrev = true;
        } catch (Throwable e) {
            failed = true;
            LOG.error("FrameGen disabled after error", e);
        } finally {
            saved.restore();
        }
    }

    // ---- ON vs OFF comparison test ----
    private static int benchPhase = 0; // 0 idle, 1 measuring OFF, 2 measuring ON
    private static long benchStart, benchReal, benchShown;
    private static double offFps;
    private static boolean benchOrigEnabled;
    private static final long BENCH_NS = 5_000_000_000L;

    public static void startBenchmark() {
        if (benchPhase != 0) return;
        benchOrigEnabled = enabled;
        enabled = false;
        havePrev = false;
        benchStart = 0;
        benchPhase = 1;
        say("FrameGen test: measuring OFF for 5 seconds, move the camera around...", true);
    }

    private static void benchFrame() {
        long now = System.nanoTime();
        if (benchStart == 0) {
            benchStart = now;
            benchReal = 0;
            benchShown = 0;
        }
        benchReal++;
        benchShown += (enabled && havePrev && !failed) ? 2 : 1;
        if (now - benchStart < BENCH_NS) return;

        double secs = (now - benchStart) / 1e9;
        double real = benchReal / secs;
        double shown = benchShown / secs;
        if (benchPhase == 1) {
            offFps = real;
            benchPhase = 2;
            benchStart = 0;
            enabled = true;
            havePrev = false;
            say("FrameGen test: measuring ON for 5 seconds...", true);
        } else {
            benchPhase = 0;
            enabled = benchOrigEnabled;
            double gain = (shown / offFps - 1.0) * 100.0;
            say(String.format(Locale.ROOT,
                "FrameGen result:  OFF = %.0f fps  |  ON = %.0f real -> %.0f shown fps  (%+.0f%%)",
                offFps, real, shown, gain), false);
            if (failed) {
                say("FrameGen hit an error and turned itself off, check the log.", false);
            } else if (shown < offFps * 1.1) {
                say("No visible gain: turn VSync ON, or the game is too heavy for the generated frame.", false);
            }
        }
    }

    private static void say(String msg, boolean overlay) {
        MinecraftClient mc = MinecraftClient.getInstance();
        mc.execute(() -> {
            if (mc.player != null) mc.player.sendMessage(Text.literal(msg), overlay);
        });
    }

    private static void init() {
        int vs = compile(GL20.GL_VERTEX_SHADER, VS);
        int fs = compile(GL20.GL_FRAGMENT_SHADER, FS);
        program = GL20.glCreateProgram();
        GL20.glAttachShader(program, vs);
        GL20.glAttachShader(program, fs);
        GL20.glLinkProgram(program);
        if (GL20.glGetProgrami(program, GL20.GL_LINK_STATUS) == 0) {
            throw new IllegalStateException("Link failed: " + GL20.glGetProgramInfoLog(program));
        }
        GL20.glDeleteShader(vs);
        GL20.glDeleteShader(fs);
        locPrev = GL20.glGetUniformLocation(program, "uPrev");
        locCur = GL20.glGetUniformLocation(program, "uCur");
        locT = GL20.glGetUniformLocation(program, "uT");
        vao = GL30.glGenVertexArrays();
        texPrev = GL11.glGenTextures();
        texCur = GL11.glGenTextures();
        ready = true;
        LOG.info("FrameGen initialised");
    }

    private static int compile(int type, String src) {
        int s = GL20.glCreateShader(type);
        GL20.glShaderSource(s, src);
        GL20.glCompileShader(s);
        if (GL20.glGetShaderi(s, GL20.GL_COMPILE_STATUS) == 0) {
            throw new IllegalStateException("Shader failed: " + GL20.glGetShaderInfoLog(s));
        }
        return s;
    }

    private static void resize(int w, int h) {
        GL13.glActiveTexture(GL13.GL_TEXTURE0);
        for (int tex : new int[] { texPrev, texCur }) {
            GL11.glBindTexture(GL11.GL_TEXTURE_2D, tex);
            GL11.glTexImage2D(GL11.GL_TEXTURE_2D, 0, GL11.GL_RGBA8, w, h, 0,
                GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, (ByteBuffer) null);
            GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MIN_FILTER, GL11.GL_LINEAR);
            GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_MAG_FILTER, GL11.GL_LINEAR);
            GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_S, GL12.GL_CLAMP_TO_EDGE);
            GL11.glTexParameteri(GL11.GL_TEXTURE_2D, GL11.GL_TEXTURE_WRAP_T, GL12.GL_CLAMP_TO_EDGE);
        }
        texW = w;
        texH = h;
    }

    private static void copyScreenTo(int tex) {
        GL30.glBindFramebuffer(GL30.GL_READ_FRAMEBUFFER, 0);
        GL13.glActiveTexture(GL13.GL_TEXTURE0);
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, tex);
        GL11.glCopyTexSubImage2D(GL11.GL_TEXTURE_2D, 0, 0, 0, 0, 0, texW, texH);
    }

    private static void draw(int a, int b, float t, int w, int h) {
        GL30.glBindFramebuffer(GL30.GL_FRAMEBUFFER, 0);
        GL11.glViewport(0, 0, w, h);
        GL11.glDisable(GL11.GL_DEPTH_TEST);
        GL11.glDisable(GL11.GL_BLEND);
        GL11.glDisable(GL11.GL_CULL_FACE);
        GL11.glDisable(GL11.GL_SCISSOR_TEST);
        GL11.glDisable(GL11.GL_STENCIL_TEST);
        GL11.glColorMask(true, true, true, true);

        GL20.glUseProgram(program);
        GL13.glActiveTexture(GL13.GL_TEXTURE0);
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, a);
        GL33.glBindSampler(0, 0);
        GL13.glActiveTexture(GL13.GL_TEXTURE1);
        GL11.glBindTexture(GL11.GL_TEXTURE_2D, b);
        GL33.glBindSampler(1, 0);
        GL20.glUniform1i(locPrev, 0);
        GL20.glUniform1i(locCur, 1);
        GL20.glUniform1f(locT, t);

        GL30.glBindVertexArray(vao);
        GL11.glDrawArrays(GL11.GL_TRIANGLES, 0, 3);
    }

    /** Saves and restores the GL state Minecraft's own renderer caches. */
    private static final class State {
        int program, vao, activeTex, tex0, tex1, samp0, samp1, readFbo, drawFbo;
        final int[] vp = new int[4];
        boolean depth, blend, cull, scissor, stencil;

        static State save() {
            State s = new State();
            s.program = GL11.glGetInteger(GL20.GL_CURRENT_PROGRAM);
            s.vao = GL11.glGetInteger(GL30.GL_VERTEX_ARRAY_BINDING);
            s.activeTex = GL11.glGetInteger(GL13.GL_ACTIVE_TEXTURE);
            GL13.glActiveTexture(GL13.GL_TEXTURE0);
            s.tex0 = GL11.glGetInteger(GL11.GL_TEXTURE_BINDING_2D);
            s.samp0 = GL11.glGetInteger(GL33.GL_SAMPLER_BINDING);
            GL13.glActiveTexture(GL13.GL_TEXTURE1);
            s.tex1 = GL11.glGetInteger(GL11.GL_TEXTURE_BINDING_2D);
            s.samp1 = GL11.glGetInteger(GL33.GL_SAMPLER_BINDING);
            GL13.glActiveTexture(s.activeTex);
            s.readFbo = GL11.glGetInteger(GL30.GL_READ_FRAMEBUFFER_BINDING);
            s.drawFbo = GL11.glGetInteger(GL30.GL_DRAW_FRAMEBUFFER_BINDING);
            GL11.glGetIntegerv(GL11.GL_VIEWPORT, s.vp);
            s.depth = GL11.glIsEnabled(GL11.GL_DEPTH_TEST);
            s.blend = GL11.glIsEnabled(GL11.GL_BLEND);
            s.cull = GL11.glIsEnabled(GL11.GL_CULL_FACE);
            s.scissor = GL11.glIsEnabled(GL11.GL_SCISSOR_TEST);
            s.stencil = GL11.glIsEnabled(GL11.GL_STENCIL_TEST);
            return s;
        }

        void restore() {
            GL13.glActiveTexture(GL13.GL_TEXTURE1);
            GL11.glBindTexture(GL11.GL_TEXTURE_2D, tex1);
            GL33.glBindSampler(1, samp1);
            GL13.glActiveTexture(GL13.GL_TEXTURE0);
            GL11.glBindTexture(GL11.GL_TEXTURE_2D, tex0);
            GL33.glBindSampler(0, samp0);
            GL13.glActiveTexture(activeTex);
            GL30.glBindVertexArray(vao);
            GL20.glUseProgram(program);
            GL30.glBindFramebuffer(GL30.GL_READ_FRAMEBUFFER, readFbo);
            GL30.glBindFramebuffer(GL30.GL_DRAW_FRAMEBUFFER, drawFbo);
            GL11.glViewport(vp[0], vp[1], vp[2], vp[3]);
            set(GL11.GL_DEPTH_TEST, depth);
            set(GL11.GL_BLEND, blend);
            set(GL11.GL_CULL_FACE, cull);
            set(GL11.GL_SCISSOR_TEST, scissor);
            set(GL11.GL_STENCIL_TEST, stencil);
        }

        private static void set(int cap, boolean on) {
            if (on) GL11.glEnable(cap); else GL11.glDisable(cap);
        }
    }
}
EOF
