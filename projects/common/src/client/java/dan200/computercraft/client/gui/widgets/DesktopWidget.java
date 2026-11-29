// Copyright Daniel Ratcliffe, 2011-2022. Do not distribute without permission.
//
// SPDX-License-Identifier: LicenseRef-CCPL

package dan200.computercraft.client.gui.widgets;

import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.GuiGraphics;
import net.minecraft.client.gui.components.AbstractWidget;
import net.minecraft.client.gui.narration.NarrationElementOutput;
import net.minecraft.network.chat.Component;

import java.util.ArrayList;
import java.util.List;

/**
 * A "desktop mode" for a computer's screen. Instead of the terminal, the whole screen is drawn as a launcher, with an
 * icon grid of applications, page dots for pagination, and an Android-style bottom navigation bar.
 * <p>
 * The desktop is purely a launcher: tapping an app icon switches to the terminal and runs that program. The desktop and
 * the terminal are mutually exclusive; they are not drawn on top of one another.
 * <p>
 * <strong>NOTE:</strong> This is an early skeleton. App entries and the launcher layout are hard-coded here, and will
 * later be read from the computer's filesystem (e.g. {@code /desktop/apps} and a {@code layout.json}).
 */
public final class DesktopWidget extends AbstractWidget {
    /** The height of the bottom navigation bar, in screen pixels. */
    private static final int NAVBAR_HEIGHT = 40;
    private static final int NAVBAR_KEY_SIZE = 28;

    private static final int GRID_TOP = 24;
    private static final int GRID_GAP = 12;
    private static final int ICON_SIZE = 48;
    private static final int ICON_TEXT_GAP = 6;

    /**
     * A single app entry on the launcher grid.
     *
     * @param label  The display label of the app.
     * @param colour The tile colour of the app icon.
     */
    private record AppEntry(String label, int colour) {
    }

    private final List<AppEntry> apps = new ArrayList<>();
    private final Runnable onToggleTerminal;

    private int page;

    public DesktopWidget(int x, int y, int width, int height, Runnable onToggleTerminal) {
        super(x, y, width, height, Component.literal("desktop"));
        this.onToggleTerminal = onToggleTerminal;

        apps.add(new AppEntry("设置", 0xFF6C63FF));
        apps.add(new AppEntry("文件", 0xFFFF9F43));
        apps.add(new AppEntry("终端", 0xFF2ECC71));
        apps.add(new AppEntry("帮助", 0xFFE74C3C));
        apps.add(new AppEntry("地图", 0xFF3498DB));
        apps.add(new AppEntry("音乐", 0xFF9B59B6));
    }

    public void setPage(int page) {
        this.page = page;
    }

    public int getPage() {
        return page;
    }

    @Override
    public void renderWidget(GuiGraphics graphics, int mouseX, int mouseY, float partialTicks) {
        var font = Minecraft.getInstance().font;
        var top = 0xFF1A1A2E;
        var bottom = 0xFF2D2D44;
        drawVerticalGradient(graphics, getX(), getY(), getX() + getWidth(), getY() + getHeight(), top, bottom);

        var columns = 4;
        var rows = 3;
        var gridWidth = columns * ICON_SIZE + (columns - 1) * GRID_GAP;
        var startX = getX() + (getWidth() - gridWidth) / 2;
        var startY = getY() + GRID_TOP;

        var iconsPerPage = columns * rows;
        var offset = page * iconsPerPage;
        for (var i = 0; i < apps.size(); i++) {
            if (i < offset || i >= offset + iconsPerPage) continue;
            var col = (i - offset) % columns;
            var row = (i - offset) / columns;
            var x = startX + col * (ICON_SIZE + GRID_GAP);
            var y = startY + row * (ICON_SIZE + GRID_GAP + ICON_TEXT_GAP);

            var hovered = mouseX >= x && mouseX < x + ICON_SIZE && mouseY >= y && mouseY < y + ICON_SIZE;
            graphics.fill(x, y, x + ICON_SIZE, y + ICON_SIZE, hovered ? 0xFFFFFFFF : apps.get(i).colour);

            var label = apps.get(i).label();
            var textWidth = font.width(label);
            var textX = x + (ICON_SIZE - textWidth) / 2;
            var textY = y + ICON_SIZE + 3;
            graphics.drawString(font, label, textX, textY, 0xFFFFFFFF);
        }

        var barY = getY() + getHeight() - NAVBAR_HEIGHT;
        graphics.fill(getX(), barY, getX() + getWidth(), getY() + getHeight(), 0xFF111122);

        var keyY = barY + (NAVBAR_HEIGHT - NAVBAR_KEY_SIZE) / 2;
        var keyGap = (getWidth() - 4 * NAVBAR_KEY_SIZE) / 5;
        var keyLabels = List.of("◀", "●", "□", "▦");
        for (var i = 0; i < 4; i++) {
            var kx = getX() + keyGap + i * (NAVBAR_KEY_SIZE + keyGap);
            graphics.fill(kx, keyY, kx + NAVBAR_KEY_SIZE, keyY + NAVBAR_KEY_SIZE, 0xFF2A2A44);
            var glyph = keyLabels.get(i);
            graphics.drawCenteredString(font, glyph, kx + NAVBAR_KEY_SIZE / 2, keyY + (NAVBAR_KEY_SIZE - font.lineHeight) / 2, 0xFFFFFFFF);
        }

        var dotY = getY() + getHeight() - NAVBAR_HEIGHT - 16;
        var pages = Math.max(1, (apps.size() + iconsPerPage - 1) / iconsPerPage);
        for (var p = 0; p < pages; p++) {
            var dx = getX() + getWidth() / 2 - (pages * 14) / 2 + p * 14;
            graphics.fill(dx, dotY, dx + 8, dotY + 8, p == page ? 0xFFFFFFFF : 0x88AAAAAA);
        }
    }

    private static void drawVerticalGradient(GuiGraphics graphics, int x1, int y1, int x2, int y2, int top, int bottom) {
        var steps = Math.max(1, y2 - y1);
        for (var y = y1; y < y2; y++) {
            var t = (y - y1) / (float) steps;
            var r = (int) lerp((top >> 16) & 0xFF, (bottom >> 16) & 0xFF, t);
            var g = (int) lerp((top >> 8) & 0xFF, (bottom >> 8) & 0xFF, t);
            var b = (int) lerp(top & 0xFF, bottom & 0xFF, t);
            graphics.fill(x1, y, x2, y + 1, 0xFF000000 | (r << 16) | (g << 8) | b);
        }
    }

    private static float lerp(float a, float b, float t) {
        return a + (b - a) * t;
    }

    @Override
    public boolean mouseClicked(double mouseX, double mouseY, int button) {
        if (!this.visible || button != 0) return false;

        var x = (int) mouseX;
        var y = (int) mouseY;
        var barY = getY() + getHeight() - NAVBAR_HEIGHT;
        if (y >= barY && y < getY() + getHeight()) {
            var keyY = barY + (NAVBAR_HEIGHT - NAVBAR_KEY_SIZE) / 2;
            var keyGap = (getWidth() - 4 * NAVBAR_KEY_SIZE) / 5;
            for (var i = 0; i < 4; i++) {
                var kx = getX() + keyGap + i * (NAVBAR_KEY_SIZE + keyGap);
                if (x >= kx && x < kx + NAVBAR_KEY_SIZE && y >= keyY && y < keyY + NAVBAR_KEY_SIZE) {
                    if (i == 3) onToggleTerminal.run();
                    return true;
                }
            }
            return true;
        }
        return false;
    }

    @Override
    protected void updateWidgetNarration(NarrationElementOutput output) {
    }
}
