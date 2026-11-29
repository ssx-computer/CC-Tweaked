// Copyright Daniel Ratcliffe, 2011-2022. Do not distribute without permission.
//
// SPDX-License-Identifier: LicenseRef-CCPL

package dan200.computercraft.client.gui;

import dan200.computercraft.client.gui.widgets.ComputerSidebar;
import dan200.computercraft.client.gui.widgets.DesktopWidget;
import dan200.computercraft.client.gui.widgets.TerminalWidget;
import dan200.computercraft.core.util.Nullability;
import dan200.computercraft.shared.computer.inventory.AbstractComputerMenu;
import net.minecraft.client.gui.GuiGraphics;
import net.minecraft.client.gui.components.Button;
import net.minecraft.network.chat.Component;
import net.minecraft.world.entity.player.Inventory;
import org.jspecify.annotations.Nullable;
import org.lwjgl.glfw.GLFW;

import static dan200.computercraft.client.render.ComputerBorderRenderer.BORDER;

/**
 * A GUI for computers which renders the terminal (and border), but with no UI elements.
 * <p>
 * This is used by computers and pocket computers.
 *
 * @param <T> The concrete type of the associated menu.
 */
public final class ComputerScreen<T extends AbstractComputerMenu> extends AbstractComputerScreen<T> {
    /** The two mutually-exclusive display modes of a computer's screen. */
    private enum Mode {
        DESKTOP, TERMINAL
    }

    private Mode mode = Mode.DESKTOP;
    private @Nullable DesktopWidget desktop;
    private @Nullable Button desktopButton;

    public ComputerScreen(T container, Inventory player, Component title) {
        super(container, player, title, BORDER);

        imageWidth = TerminalWidget.getWidth(terminalData.getWidth()) + BORDER * 2 + AbstractComputerMenu.SIDEBAR_WIDTH;
        imageHeight = TerminalWidget.getHeight(terminalData.getHeight()) + BORDER * 2;
    }

    @Override
    protected void init() {
        super.init();

        var desktopX = leftPos + AbstractComputerMenu.SIDEBAR_WIDTH;
        var desktopW = imageWidth - AbstractComputerMenu.SIDEBAR_WIDTH;
        desktop = addRenderableWidget(new DesktopWidget(
            desktopX, topPos, desktopW, imageHeight, this::setTerminalMode
        ));

        // A button, shown only in the terminal, to get back to the desktop. Ctrl+D is also bound below.
        desktopButton = addRenderableWidget(Button.builder(Component.literal("▦ 桌面"), b -> setDesktopMode())
            .bounds(leftPos + AbstractComputerMenu.SIDEBAR_WIDTH + BORDER, topPos + imageHeight - 24, 60, 20)
            .build());

        applyMode();
    }

    @Override
    public boolean keyPressed(int key, int scancode, int modifiers) {
        if (key == GLFW.GLFW_KEY_D && (modifiers & GLFW.GLFW_MOD_CONTROL) != 0) {
            toggleMode();
            return true;
        }
        return super.keyPressed(key, scancode, modifiers);
    }

    private void toggleMode() {
        mode = mode == Mode.DESKTOP ? Mode.TERMINAL : Mode.DESKTOP;
        applyMode();
    }

    private void applyMode() {
        if (desktop == null || terminal == null || desktopButton == null) return;
        var inDesktop = mode == Mode.DESKTOP;
        desktop.visible = inDesktop;
        terminal.visible = !inDesktop;
        desktopButton.visible = !inDesktop;
    }

    private void setTerminalMode() {
        mode = Mode.TERMINAL;
        applyMode();
    }

    private void setDesktopMode() {
        mode = Mode.DESKTOP;
        applyMode();
    }

    @Override
    protected TerminalWidget createTerminal() {
        return new TerminalWidget(
            terminalData, computerInput, computerActions,
            leftPos + AbstractComputerMenu.SIDEBAR_WIDTH + BORDER, topPos + BORDER
        );
    }

    @Override
    public void renderBg(GuiGraphics graphics, float partialTicks, int mouseX, int mouseY) {
        // Draw a border around the terminal
        var terminal = getTerminal();
        var computerTextures = GuiSprites.getComputerTextures(family);

        graphics.blitSprite(
            computerTextures.border(),
            terminal.getX() - BORDER, terminal.getY() - BORDER, terminal.getWidth() + BORDER * 2, terminal.getHeight() + BORDER * 2
        );
        graphics.blitSprite(
            Nullability.assertNonNull(computerTextures.sidebar()),
            leftPos, topPos + sidebarYOffset, AbstractComputerMenu.SIDEBAR_WIDTH, ComputerSidebar.HEIGHT
        );
    }
}
