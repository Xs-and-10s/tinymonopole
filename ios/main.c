// The whole app is the Odin static library (libtinymonopole.a). This file only
// exists because an Xcode app target needs a C `main`.
extern int tinymonopole_main(int argc, char *argv[]);

int main(int argc, char *argv[]) {
    return tinymonopole_main(argc, argv);
}
