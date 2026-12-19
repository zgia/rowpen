//
//  SPDatabaseStructure.m
//  sequel-pro
//
//  Created by Hans-Jörg Bibiko on March 25, 2010.
//  Copyright (c) 2010 Hans-Jörg Bibiko. All rights reserved.
//
//  Permission is hereby granted, free of charge, to any person
//  obtaining a copy of this software and associated documentation
//  files (the "Software"), to deal in the Software without
//  restriction, including without limitation the rights to use,
//  copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the
//  Software is furnished to do so, subject to the following
//  conditions:
//
//  The above copyright notice and this permission notice shall be
//  included in all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
//  EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
//  OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
//  NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
//  HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
//  WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
//  FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
//  OTHER DEALINGS IN THE SOFTWARE.
//
//  More info at <https://github.com/sequelpro/sequelpro>

#import "SPDatabaseStructure.h"
#import "SPDatabaseDocument.h"
#import "SPTablesList.h"
#import "SPThreadAdditions.h"
#import "rowpen-Swift.h"
#import <pthread.h>

@interface SPDatabaseStructure ()

- (void)_destroy:(NSNotification *)notification;

- (void)_updateGlobalVariablesWithStructure:(NSDictionary *)aStructure;
- (void)_cloneConnectionFromConnection:(SADatabaseConnection *)aConnection;
- (BOOL)_ensureConnectionUnsafe; // Use _checkConnection instead, where possible

- (void)_addToListAndWaitForFrontCancellingOtherThreads:(BOOL)killOthers;
- (void)_removeThreadFromList;
- (void)_cancelAllThreadsAndWait;
- (BOOL)_checkConnection;

@end

#pragma mark -

@implementation SPDatabaseStructure

#pragma mark -
#pragma mark Setup and teardown

/**
 * Prevent SPDatabaseStructure from being init'd normally.
 */
- (instancetype)init
{
	[NSException raise:NSInternalInconsistencyException format:@"SPDatabaseStructures should not be init'd directly; use initWithDelegate: instead."];
	return nil;
}

/**
 * Standard init method, constructing the SPDatabaseStructure around a SADatabase
 * connection pointer and a delegate.
 */
- (instancetype)initWithDelegate:(SPDatabaseDocument *)theDelegate
{
	if ((self = [super init])) {

		// Keep a weak reference to the delegate
		_delegate = theDelegate;

		// Start with no root connection
		sqliteConnection = nil;

		// Set up the document’s schema cache
		structureRetrievalThreads = [[NSMutableArray alloc] init];
		structure = [[NSMutableDictionary alloc] initWithCapacity:1];

		[[NSNotificationCenter defaultCenter] addObserver:self
		                                         selector:@selector(_destroy:)
		                                             name:SPDocumentWillCloseNotification
		                                           object:nil];

		// Set up the connection, thread management and data locks
		pthread_mutex_init(&threadManagementLock, NULL);
		pthread_mutex_init(&dataLock, NULL);
		pthread_mutex_init(&connectionCheckLock, NULL);
	}

	return self;
}

/**
 * Rather than supplying a connection to SPDatabaseStructure, the class instead
 * will set up its own connection to allow background querying.  The supplied
 * connection will be used to look up details for the clone process.
 */
- (void)setConnectionToClone:(SADatabaseConnection *)aConnection
{
  SPLog(@"setConnectionToClone");
	// Perform the task in a background thread to avoid blocking the UI
	[NSThread detachNewThreadWithName:SPCtxt(@"SPDatabaseStructure clone connection task",self.delegate)
							   target:self 
							 selector:@selector(_cloneConnectionFromConnection:) 
							   object:aConnection];
}

#pragma mark -
#pragma mark Information

- (SADatabaseConnection *)connection
{
	// this much is needed to make the accessor atomic and thread-safe
	pthread_mutex_lock(&connectionCheckLock);
	SADatabaseConnection *c = sqliteConnection;
	pthread_mutex_unlock(&connectionCheckLock);
	return c;
}

- (SPDatabaseDocument *)delegate
{
	return _delegate;
}

#pragma mark -
#pragma mark Structure retrieval for SQL completion

- (void)queryDbStructureInBackgroundWithUserInfo:(NSDictionary *)userInfo
{
	[NSThread detachNewThreadWithName:SPCtxt(@"SQL completion schema query", self.delegate)
							   target:self
							 selector:@selector(queryDbStructureWithUserInfo:)
							   object:userInfo];
}

- (void)queryDbStructureWithUserInfo:(NSDictionary *)userInfo
{
	@autoreleasepool {

		[self _addToListAndWaitForFrontCancellingOtherThreads:[[userInfo objectForKey:@"cancelQuerying"] boolValue]];
		if([[NSThread currentThread] isCancelled]) {
			[self _removeThreadFromList];
			return;
		}

		NSString *connectionID = [self.delegate connectionID];
		if ([connectionID length] < 2) {
			[self _removeThreadFromList];
			return;
		}

		NSMutableDictionary *queriedStructure = [NSMutableDictionary dictionaryWithDictionary:[[self structure] objectForKey:connectionID]];

		// Retrieve all the databases known of by the delegate
		NSMutableArray *connectionDatabases = [NSMutableArray array];
		[connectionDatabases addObjectsFromArray:[self.delegate allSystemDatabaseNames]];
		[connectionDatabases addObjectsFromArray:[self.delegate allDatabaseNames]];

		// Add all known databases coming from connection if they aren't parsed yet
		for (id db in connectionDatabases) {
			NSString *dbid = [NSString stringWithFormat:@"%@%@%@", connectionID, SPUniqueSchemaDelimiter, db];
			if(![queriedStructure objectForKey:dbid]) {
				[queriedStructure setObject:db forKey:dbid];
			}
		}

		// Drop schemas that are no longer attached.
		NSArray *keys = [queriedStructure allKeys];
		for(id key in keys) {
			NSString *db = [[key componentsSeparatedByString:SPUniqueSchemaDelimiter] objectAtIndex:1];
			if(![connectionDatabases containsObject:db]) {
				[queriedStructure removeObjectForKey:key];
			}
		}

		NSString *currentDatabase = ([self.delegate respondsToSelector:@selector(database)])? [self.delegate database] : nil;

		// Determine whether the database details need to be queried.
		BOOL shouldQueryStructure = YES;
		NSString *db_id = nil;

		// If no database is selected, no need to check further
		if(![currentDatabase length]) {
			shouldQueryStructure = NO;
		}
		// Otherwise, build up the schema key for the database to be retrieved.
		else {
			db_id = [NSString stringWithFormat:@"%@%@%@", connectionID, SPUniqueSchemaDelimiter, currentDatabase];

			// Check to see if a cache already exists for the database.
			if ([[queriedStructure objectForKey:db_id] isKindOfClass:[NSDictionary class]]) {

				// The cache is available. If the `sqlite` or `information_schema` databases are being queried,
				// never requery as their structure will never change.
				// 5.5.3+ also has performance_schema meta database
				if ([currentDatabase isInArray:@[@"sqlite",@"information_schema",@"performance_schema"]]) {
					shouldQueryStructure = NO;
				}
				// Otherwise, if the forceUpdate flag wasn't supplied or evaluates to false, also don't update.
				else if (![[userInfo objectForKey:@"forceUpdate"] boolValue]) {
					shouldQueryStructure = NO;
				}
			}
		}

		// If it has been determined that no new structure needs to be retrieved, clean up and return.
		if (!shouldQueryStructure) {
			[self _updateGlobalVariablesWithStructure:queriedStructure];
			[self _removeThreadFromList];
			return;
		}

		// Retrieve the tables and views for this database from SPTablesList
		SPTablesList *tablesList = [self.delegate tablesListInstance];
		NSMutableArray *tablesAndViews = [NSMutableArray array];
		for (id aTable in [tablesList allTableNames]) {
			NSDictionary *aTableDict = [NSDictionary dictionaryWithObjectsAndKeys:
				aTable, @"name",
				@(SPTableTypeTable), @"type",
					nil];
			[tablesAndViews addObject:aTableDict];
		}
		for (id aView in [tablesList allViewNames]) {
			NSDictionary *aViewDict = [NSDictionary dictionaryWithObjectsAndKeys:
				aView, @"name",
				@(SPTableTypeView), @"type",
					nil];
			[tablesAndViews addObject:aViewDict];
		}

		// Do not parse more than 2000 tables/views per db
		if ([tablesAndViews count] > 2000) {
			NSLog(@"%lu items in database %@. Only 2000 items can be parsed. Stopped parsing.", (unsigned long)[tablesAndViews count], currentDatabase);

			[self _removeThreadFromList];
			return;
		}

		// Set up the database as an empty mutable dictionary ready for tables, and store a reference
		[queriedStructure safeSetObject:[NSMutableDictionary dictionary] forKey:db_id];
		NSMutableDictionary *databaseStructure = [queriedStructure objectForKey:db_id];

		SADatabaseResult *theResult;

		// Loop through the known tables and views, retrieving details for each
		for (NSDictionary *aTableDict in tablesAndViews) {

			// Extract the name
			NSString *aTableName = [aTableDict safeObjectForKey:@"name"];

			if(![aTableName isKindOfClass:[NSString class]] || ![aTableName length]) continue;

			// check the connection.
			// also NO if thread is cancelled which is fine, too (same consequence).
			if(![self _checkConnection]) {
				[self _removeThreadFromList];
			 return;
		 }

			theResult = [sqliteConnection columnMetadataForTable:aTableName inDatabase:currentDatabase];
			if (!theResult) continue;

			NSString *table_id = [NSString stringWithFormat:@"%@%@%@", db_id, SPUniqueSchemaDelimiter, aTableName];
			databaseStructure[table_id] = [SASQLCompletionScope tableWithMetadata:theResult.allRows
			                                                               key:table_id
			                                                              type:aTableDict[@"type"]
			                                                         delimiter:SPUniqueSchemaDelimiter];

			// Allow a tiny pause between iterations
			usleep(10);
		}

		// Update the global variables
		[self _updateGlobalVariablesWithStructure:queriedStructure];

		// Remove this thread from the processing stack
		[self _removeThreadFromList];
	}
}

- (BOOL)isQueryingDatabaseStructure
{
	pthread_mutex_lock(&threadManagementLock);
	BOOL returnValue = ([structureRetrievalThreads count] > 0);
	pthread_mutex_unlock(&threadManagementLock);

	return returnValue;
}

#pragma mark -
#pragma mark Structure information

/**
 * Returns a dict containing the structure of all available databases
 */
- (NSDictionary *)structure
{
	pthread_mutex_lock(&dataLock);
	NSDictionary *d = [NSDictionary dictionaryWithDictionary:structure];
	pthread_mutex_unlock(&dataLock);

	return d;
}


#pragma mark -

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	
	[self _destroy:nil];
	
	pthread_mutex_destroy(&threadManagementLock);
	pthread_mutex_destroy(&dataLock);
	pthread_mutex_destroy(&connectionCheckLock);

}

#pragma mark -
#pragma mark Private API

/**
 * Ensure that processing is completed.
 */
- (void)_destroy:(NSNotification *)notification {
    if ([notification.object isKindOfClass:[SPDatabaseDocument class]]) {
        SPDatabaseDocument *document = (SPDatabaseDocument *)[notification object];
        if (self.delegate == document) {
            self.delegate = nil;

            // Ensure all the retrieval threads have ended
            [self _cancelAllThreadsAndWait];
        }
    }
}

/**
 * Update the global variables, using the data lock for multithreading safety.
 */
- (void)_updateGlobalVariablesWithStructure:(NSDictionary *)aStructure
{

	NSString *connectionID = [self.delegate connectionID];

	// Return if the delegate indicates disconnection
	if([connectionID length] < 2) return;

	pthread_mutex_lock(&dataLock);

	[structure setObject:aStructure forKey:connectionID];

	pthread_mutex_unlock(&dataLock);
}

/**
 * Set up a new connection in a background thread
 */
- (void)_cloneConnectionFromConnection:(SADatabaseConnection *)aConnection
{
	@autoreleasepool {
		pthread_mutex_lock(&connectionCheckLock);

		// If a connection is already set, ensure it's idle before releasing it
		if (sqliteConnection) {
			[self _cancelAllThreadsAndWait];
		}

		// The structure reader shares the document's serialized SQLite handle.
		sqliteConnection = aConnection;

		// Trigger the connection
		[self _ensureConnectionUnsafe];

		pthread_mutex_unlock(&connectionCheckLock);
	}
}

/**
 * Check if the SQLite connection is still available (reconnecting if possible)
 *
 * **Unsafe** means this function holds no lock on connectionCheckLock.
 * You MUST obtain that lock before calling this method!
 *
 * WARNING: This method may return NO if the current thread is cancelled!
 *          You MUST check the isCancelled flag before using the result!
 */
- (BOOL)_ensureConnectionUnsafe
{
  SPLog(@"_ensureConnectionUnsafe");
	if (!sqliteConnection || !self.delegate) return NO;

	// Check the connection state
	if ([sqliteConnection isConnected] && [sqliteConnection checkConnectionIfNecessary]) return YES;
	
	// the result of checkConnection may be meaningless if the thread was cancelled during execution. (issue #2353)
	if([[NSThread currentThread] isCancelled]) return NO;

	// The connection isn't connected.  Check the parent connection state, and if that
	// also isn't connected, return.
	if (![[self.delegate getConnection] isConnected]) return NO;

	// Copy the local port from the parent connection, in case a proxy has changed
	[sqliteConnection setPort:[[self.delegate getConnection] port]];

	// Attempt a connection
	if (![sqliteConnection connect]) return NO;

	// Ensure the encoding is set to UTF8mb4
	[sqliteConnection setEncoding:@"utf8mb4"];

	// Return success
	return YES;
}

/**
 * Wait until either
 *   * there are no other threads of this object doing structure retrievals
 *   * or the current thread was cancelled
 *
 * @param killOthers Whether to cancel all other running threads first
 */
- (void)_addToListAndWaitForFrontCancellingOtherThreads:(BOOL)killOthers
{
	// Lock the management lock
	pthread_mutex_lock(&threadManagementLock);
	
	// If 'cancelQuerying' is set try to interrupt any current querying
	if (killOthers) {
		for (NSThread *eachThread in structureRetrievalThreads) {
			[eachThread cancel];
		}
	}
	
	// Add this thread to the group
	[structureRetrievalThreads addObject:[NSThread currentThread]];
	
	// Only allow one request to be running against the server at any one time, to prevent
	// escessive server i/o or slowdown.  Loop until this is the first thread in the array
	while ([structureRetrievalThreads objectAtIndex:0] != [NSThread currentThread]) {
		pthread_mutex_unlock(&threadManagementLock);
		
		if ([[NSThread currentThread] isCancelled]) return;
		
		usleep(1000000);
		
		pthread_mutex_lock(&threadManagementLock);
	}
	pthread_mutex_unlock(&threadManagementLock);
}

/**
 * Remove the current thread from the list of running threads
 */
- (void)_removeThreadFromList
{
	pthread_mutex_lock(&threadManagementLock);
	[structureRetrievalThreads removeObject:[NSThread currentThread]];
	pthread_mutex_unlock(&threadManagementLock);
}

/**
 * Cancel all running threads and wait until they have exited
 */
- (void)_cancelAllThreadsAndWait
{
	pthread_mutex_lock(&threadManagementLock);
	
	for (NSThread *eachThread in structureRetrievalThreads) {
		[eachThread cancel];
	}
	
	while ([structureRetrievalThreads count]) {
		pthread_mutex_unlock(&threadManagementLock);
		usleep(100000);
		pthread_mutex_lock(&threadManagementLock);
	}
	
	pthread_mutex_unlock(&threadManagementLock);
}

/**
 * @return YES if the connection is available
 *         NO  if either the connection failed, or this thread was cancelled
 *
 * You MUST check the thread's isCancelled flag before doing other stuff on negative return!
 */
- (BOOL)_checkConnection
{
	while (1) {
		// we can fail to get the lock for two reasons
		//   1. another thread is running this code
		//        => a regular pthread_mutex_lock() would be fine, it would succeed once the other thread is done
		//   2. another thread is running _cloneConnectionFromConnection
		//        => that method will not let go of the lock until all other threads have exited.
		//           Since we are an "other thread", calling pthread_mutex_lock() would result in a deadlock!
		// That is why we try to get the lock and if that fails check if we are cancelled (indicating the 2. case).
		if(pthread_mutex_trylock(&connectionCheckLock) == ESUCCESS) {
			break;
		}
		
		// If this thread has been cancelled, abort
		if([[NSThread currentThread] isCancelled]) {
			return NO;
		}
		
		usleep(100000);
	}
	// we now hold the connectionCheckLock!
	
	BOOL cancelThread = ([[NSThread currentThread] isCancelled]);
	BOOL connected = NO;
	
	if (!cancelThread) {
		// Check connection state before use
		connected = [self _ensureConnectionUnsafe]; // also does a thread canellation check
	}
	
	pthread_mutex_unlock(&connectionCheckLock);
	
	return connected; // cancelThread → ¬connected
}

@end
