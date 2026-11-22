# SQLCipher Community Edition

The amalgamation and licenses come from SQLCipher v4.19.0, commit
`c4b275a47932888216bade83aff2bbc73df0ff85`, in the
[upstream repository](https://github.com/sqlcipher/sqlcipher/tree/v4.19.0).
Generate the amalgamation with `./configure --with-tempstore=yes --disable-tcl --enable-fts5`
and `make sqlite3.c sqlite3.h`. RowPen builds it through
`Source/Database/SASQLCipher.c` with the CommonCrypto provider for macOS.
