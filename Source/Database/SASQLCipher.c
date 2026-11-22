// SQLCipher Community Edition using Apple's CommonCrypto provider.
#define SQLITE_HAS_CODEC 1
#define SQLCIPHER_CRYPTO_CC 1
#define SQLITE_TEMP_STORE 2
#define SQLITE_EXTRA_INIT sqlcipher_extra_init
#define SQLITE_EXTRA_SHUTDOWN sqlcipher_extra_shutdown
#define SQLITE_ENABLE_COLUMN_METADATA 1
#define SQLITE_ENABLE_FTS3 1
#define SQLITE_ENABLE_FTS3_PARENTHESIS 1
#define SQLITE_ENABLE_FTS5 1
#define SQLITE_ENABLE_RTREE 1
#define SQLITE_ENABLE_DBSTAT_VTAB 1
#define SQLITE_ENABLE_MATH_FUNCTIONS 1
#define SQLITE_OMIT_LOAD_EXTENSION 1
#define SQLITE_API __attribute__((visibility("hidden")))
#include "../../Frameworks/SQLCipher/sqlite3.c"
