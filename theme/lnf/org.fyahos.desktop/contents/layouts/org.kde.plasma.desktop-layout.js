// FyahOS — distribución del escritorio al estilo Windows 11 (Plasma 6).
// Barra inferior flotante con el menú inicio y las apps centradas; bandeja y reloj a la derecha.

var WALLPAPER = "file:///usr/share/wallpapers/FyahOS/contents/images/3840x2160.jpg";

var desktopsArray = desktopsForActivity(currentActivity());
for (var j = 0; j < desktopsArray.length; j++) {
    var d = desktopsArray[j];
    d.wallpaperPlugin = "org.kde.image";
    d.currentConfigGroup = ["Wallpaper", "org.kde.image", "General"];
    d.writeConfig("Image", WALLPAPER);
    d.writeConfig("FillMode", 2); // escalar y recortar
}

var panel = new Panel;
panel.location = "bottom";
panel.height = Math.round(gridUnit * 2.6);
panel.floating = true;
panel.hiding = "none";
panel.lengthMode = "fill";
panel.currentConfigGroup = [];
panel.writeConfig("panelOpacity", 0); // adaptable: transparente sobre el fondo, opaca con ventanas maximizadas

var leftSpacer = panel.addWidget("org.kde.plasma.panelspacer");
leftSpacer.currentConfigGroup = ["General"];
leftSpacer.writeConfig("expanding", true);

// Menú inicio con el logo de FyahOS
var kickoff = panel.addWidget("org.kde.plasma.kickoff");
kickoff.currentConfigGroup = ["Shortcuts"];
kickoff.writeConfig("global", "Alt+F1");
kickoff.currentConfigGroup = ["General"];
kickoff.writeConfig("icon", "fyahos");
kickoff.writeConfig("favoritesPortedToKAstats", "true");
kickoff.writeConfig("showActionButtonCaptions", "false");
kickoff.writeConfig("compactMode", "true");
kickoff.writeConfig("favoritesDisplay", 0);   // favoritos en cuadrícula, como Windows 11
kickoff.writeConfig("applicationsDisplay", 1);
kickoff.writeConfig("systemFavorites", "lock-screen\\,logout\\,save-session\\,reboot\\,shutdown");

panel.addWidget("org.kde.milou");

var tasks = panel.addWidget("org.kde.plasma.icontasks");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", [
    "applications:systemsettings.desktop",
    "preferred://filemanager",
    "preferred://browser",
    "applications:steam.desktop",
    "applications:com.heroicgameslauncher.hgl.desktop",
    "applications:com.discordapp.Discord.desktop",
    "applications:fyah-optimizer.desktop"
].join(","));
tasks.writeConfig("iconSpacing", 1);
tasks.writeConfig("indicateAudioStreams", true);
tasks.writeConfig("maxStripes", 1);

var rightSpacer = panel.addWidget("org.kde.plasma.panelspacer");
rightSpacer.currentConfigGroup = ["General"];
rightSpacer.writeConfig("expanding", true);

panel.addWidget("org.kde.plasma.systemtray");

var clock = panel.addWidget("org.kde.plasma.digitalclock");
clock.currentConfigGroup = ["Appearance"];
clock.writeConfig("showDate", true);
clock.writeConfig("dateFormat", "shortDate");
clock.writeConfig("use24hFormat", 2);

panel.addWidget("org.kde.plasma.showdesktop");
