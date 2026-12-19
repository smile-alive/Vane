# dmgbuild 的配置，app 由 make dmg 传入，相对路径从仓库根目录算起。
import os

files = [defines["app"]]
symlinks = {"Applications": "/Applications"}

# dmgbuild 会自动合并同目录下的 background@2x.png。
background = "DMG/background.png"
# 高度是 400 的背景图加 32 的标题栏。用户在 Finder 里打开的路径栏和状态栏会盖住底部 56，
# DMG 关不掉它们，所以文字和图标都放在上方 344 以内。
window_rect = ((200, 200), (660, 432))
icon_size = 128
text_size = 12
# 背景图里的气流线按这两个位置画，改动时要一起改。
icon_locations = {"Vane.app": (170, 204), "Applications": (490, 204)}


# 用户开了显示隐藏文件时，Finder 会列出 .background.tiff 并撑出滚动条，但始终不列出 ._ 开头的文件。
# 背景图的 alias 记录了文件 ID，改名后 Finder 仍能找到；这依赖默认的 HFS+，换格式要重新验证。
def create_hook(mount_point, options):
    os.rename(
        os.path.join(mount_point, ".background.tiff"),
        os.path.join(mount_point, "._background.tiff"),
    )
