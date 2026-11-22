//
//  SPConnectionController.h
//  RowPen
//
//  SQLite connection coordinator.
//
//  This class used to own the large "connect to a SQLite server" screen
//  (TCP/IP, socket, SSH tunnel, SSL, AWS IAM and Vault tabs).  RowPen now
//  opens a local SQLite file, so the controller is reduced to asking for a
//  file, opening it and handing the resulting connection to the document.
//
//  The legacy property surface is kept as plain state so the document's
//  window-title and session (.spf) code keeps one source of truth while it is
//  migrated to file-based sessions.
//

#import <Cocoa/Cocoa.h>
#import "SPConnectionControllerDelegateProtocol.h"

@protocol SADatabaseDocumentProviding;
@class SADatabaseConnection;

typedef NS_ENUM(NSInteger, SPConnectionTimeZoneMode) {
    SPConnectionTimeZoneModeUseServerTZ,
    SPConnectionTimeZoneModeUseSystemTZ,
    SPConnectionTimeZoneModeUseFixedTZ
};

@interface SPConnectionController : NSObject

/// The document (or other host) this controller connects for.
@property (readwrite, weak) id<SADatabaseDocumentProviding> dbDocument;

/// Delegate notified when a connection attempt starts or fails.
@property (readwrite, weak) id<SPConnectionControllerDelegateProtocol> delegate;

/// Full path of the SQLite file to open.  Set before `-initiateConnection:`
/// when a session is being restored.
@property (readwrite, copy) NSString *filePath;

/// A user-facing name for the connection; for SQLite this is the file name.
@property (readwrite, strong) NSString *name;

/// The schema name exposed to the rest of the application ("main").
@property (readwrite, strong) NSString *database;

/// The database file path, exposed through the legacy `host` accessor so
/// window-title and session code keeps working.
@property (readwrite, strong) NSString *host;
@property (readwrite, strong) NSString *user;
@property (readwrite, strong) NSString *port;
@property (readwrite, strong) NSString *socket;

@property (readwrite, assign) NSInteger type;
@property (readwrite, assign) NSInteger colorIndex;
@property (readwrite, copy) NSString *awsProfile;
@property (readwrite, copy) NSString *awsRegion;

@property (readwrite, copy) NSString *sshHost;
@property (readwrite, copy) NSString *sshUser;
@property (readwrite, copy) NSString *sshPort;

@property (readwrite, copy) NSString *vaultHost;
@property (readwrite, copy) NSString *vaultPort;
@property (readwrite, copy) NSString *vaultOIDCMount;
@property (readwrite, copy) NSString *vaultCredentialsPath;


@property (readonly) BOOL isConnecting;
@property (readonly) BOOL isEditingConnection;
@property (readonly, strong) id selectedFavorite;
@property (readonly) BOOL isConnectedViaSSL;
@property (readonly) id sshTunnel;
@property (readonly) NSTableView *favoritesOutlineView;

- (instancetype)initWithDocument:(id<SADatabaseDocumentProviding>)document;

/// Asks for a SQLite file (unless one was supplied) and opens it.
- (void)initiateConnection:(id)sender;

- (void)cancelConnection:(id)sender;
- (void)updateFavoriteNextKeyView;
- (void)updateFavoriteSelection:(id)sender;
- (void)selectQuickConnectItem;
- (void)addFavoriteUsingCurrentDetails:(id)sender;

@end
