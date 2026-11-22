//
//  SPConnectionController.m
//  RowPen
//
//  SQLite connection coordinator.
//

#import "SPConnectionController.h"
#import "SADatabaseConnection.h"
#import <sqlite3.h>
#import "rowpen-Swift.h"

@interface SPConnectionController () {
    BOOL _isConnecting;
}
@end

@implementation SPConnectionController

- (instancetype)initWithDocument:(id<SADatabaseDocumentProviding>)document
{
    self = [super init];
    if (self) {
        _dbDocument = document;
        _database = @"main";
        _name = @"";
        _host = @"";
        _user = @"";
        _port = @"";
        _socket = @"";
        _colorIndex = 0;
        _isConnecting = NO;
    }
    return self;
}

#pragma mark - Connection

- (void)initiateConnection:(id)sender
{
    if (_isConnecting) {
        return;
    }

    NSString *path = [self.filePath length] ? self.filePath : ([self.host length] ? self.host : nil);

    if (![path length]) {
        path = [SADatabaseFilePicker choosePath];
        if (!path) {
            [self.delegate connectionControllerConnectAttemptFailed:self];
            return;
        }
    }

    _isConnecting = YES;
    [self.dbDocument setIsProcessing:YES];
    [self.delegate connectionControllerInitiatingConnection:self];

    SADatabaseConnection *connection = [[SADatabaseConnection alloc] init];
    NSError *error = nil;

    if (![connection openDatabaseAtPath:path createIfMissing:NO error:&error]) {
        NSString *prompt = NSLocalizedString(@"This file may be encrypted. Enter its SQLCipher password.", @"Encrypted database prompt");
        while (error.code == SQLITE_NOTADB) {
            NSAlert *alert = [NSAlert new];
            alert.messageText = path.lastPathComponent;
            alert.informativeText = prompt;
            NSSecureTextField *field = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
            alert.accessoryView = field;
            [alert addButtonWithTitle:NSLocalizedString(@"Unlock", @"Open encrypted database")];
            [alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"Cancel")];
            alert.window.initialFirstResponder = field;
            if ([alert runModal] != NSAlertFirstButtonReturn) { error = nil; break; }
            NSData *key = [field.stringValue dataUsingEncoding:NSUTF8StringEncoding];
            field.stringValue = @"";
            if (key.length && [connection openDatabaseAtPath:path passphrase:key createIfMissing:NO error:&error]) break;
            prompt = NSLocalizedString(@"Could not unlock the database. Check the password and file format.", @"Retry SQLCipher password");
        }
    }
    if (!connection.isConnected) {
        _isConnecting = NO;
        [self.dbDocument setIsProcessing:NO];
        if (error) [self _presentOpenFailure:error forPath:path];
        [self.delegate connectionControllerConnectAttemptFailed:self];
        return;
    }

    self.filePath = path;
    self.host = path;
    self.name = [path lastPathComponent];
    self.database = [connection databaseDisplayName];
    _isConnecting = NO;

    [connection setDatabase:self.database];
    [self.dbDocument setIsProcessing:NO];
    [self.dbDocument setConnection:connection];
    [[NSDocumentController sharedDocumentController] noteNewRecentDocumentURL:[NSURL fileURLWithPath:path]];
    [self.dbDocument updateWindowTitle:self];
}

- (void)_presentOpenFailure:(NSError *)error forPath:(NSString *)path
{
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = NSLocalizedString(@"Unable to open the database", @"title of the alert shown when a SQLite file cannot be opened");
    alert.informativeText = [NSString stringWithFormat:NSLocalizedString(@"“%@” could not be opened as a SQLite database.\n\n%@",
                                                                        @"body of the alert shown when a SQLite file cannot be opened; $1 = file name, $2 = reason"),
                             [path lastPathComponent],
                             [error localizedDescription] ?: NSLocalizedString(@"The file is not a valid SQLite database.", @"fallback reason when a SQLite file cannot be opened")];
    alert.alertStyle = NSAlertStyleWarning;

    NSWindow *window = [self.dbDocument parentWindowControllerWindow];
    if (window) {
        [alert beginSheetModalForWindow:window completionHandler:nil];
    } else {
        [alert runModal];
    }
}

- (void)cancelConnection:(id)sender
{
    _isConnecting = NO;
}

#pragma mark - Legacy accessors

- (void)updateFavoriteNextKeyView
{
}

- (void)updateFavoriteSelection:(id)sender
{
}

- (void)selectQuickConnectItem
{
}

- (void)addFavoriteUsingCurrentDetails:(id)sender
{
}


- (BOOL)isConnecting
{
    return _isConnecting;
}

- (BOOL)isEditingConnection
{
    return NO;
}

- (id)selectedFavorite
{
    return nil;
}


- (BOOL)isConnectedViaSSL
{
    return NO;
}

- (id)sshTunnel
{
    return nil;
}

- (NSTableView *)favoritesOutlineView
{
    return nil;
}

@end
