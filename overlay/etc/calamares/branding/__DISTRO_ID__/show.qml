import QtQuick 2.15
import calamares.slideshow 1.0

// Diapositivas que se ven mientras se instala
Presentation {
    id: presentation

    Timer {
        interval: 7000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    component Card: Slide {
        property string title
        property string body
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#0e0b1c" }
                GradientStop { position: 1.0; color: "@ACCENT_HEX@" }
            }
        }
        Column {
            anchors.centerIn: parent
            width: parent.width * 0.75
            spacing: 18
            Text {
                width: parent.width
                text: title
                color: "white"
                font.pixelSize: 34
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
            Text {
                width: parent.width
                text: body
                color: "#e6e1ff"
                font.pixelSize: 18
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
            }
        }
    }

    Card {
        title: "Bienvenido a @DISTRO_NAME@"
        body: "Moderno como KDE Plasma, limpio como GNOME. Pulsa la tecla Super para ver todas tus ventanas y buscar."
    }
    Card {
        title: "Gráficos AMD siempre al día"
        body: "Mesa y el kernel XanMod se actualizan solos: cada nueva versión llega a tu equipo sin que hagas nada."
    }
    Card {
        title: "Miles de apps a un clic"
        body: "Discover instala aplicaciones de Flathub y de Ubuntu. Sin snaps."
    }
    Card {
        title: "Listo para jugar"
        body: "Vulkan, GameMode y librerías de 32 bits incluidas para Steam y Proton."
    }

    function onActivate() { presentation.currentSlide = 0; }
    function onLeave() { }
}
