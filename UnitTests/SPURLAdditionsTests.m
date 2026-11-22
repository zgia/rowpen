//
//  SPURLAdditions.m
//  Unit Tests
//
//  Created by James on 12/12/2020.
//  Copyright © 2020-2022 Sequel-Ace. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "SPFunctions.h"
#import "SPConstants.h"
#import "SPTestingUtils.h"

@interface SPURLAdditionsTests : XCTestCase

@end

@implementation SPURLAdditionsTests


- (void)testExample {
    // This is an example of a functional test case.
    // Use XCTAssert and related functions to verify your tests produce the correct results.

	NSURL *tmp = [NSURL fileURLWithPath:@"jimmy"];
	NSURL *tmp2 = [NSURL fileURLWithPath:@"jimmy" isDirectory:NO];

	XCTAssertEqualObjects(tmp, tmp2);
}

- (void)testSQLiteURLParserSupportsExplicitAWSIAMType
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com:3306/my_database?type=aws_iam&aws_profile=production&aws_region=us-east-1"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertFalse(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPAWSIAMConnection");
	XCTAssertEqualObjects(details[@"host"], @"db.example.com");
	XCTAssertEqualObjects(details[@"user"], @"db_user");
	XCTAssertEqualObjects(details[@"database"], @"my_database");
	XCTAssertEqualObjects(details[@"port"], @3306);
	XCTAssertEqualObjects(details[@"aws_profile"], @"production");
	XCTAssertEqualObjects(details[@"aws_region"], @"us-east-1");
}

- (void)testSQLiteURLParserInfersAWSIAMTypeFromAWSQueryParameters
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com/my_database?aws_profile=default&aws_region=us-west-2"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertFalse(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPAWSIAMConnection");
	XCTAssertEqualObjects(details[@"aws_profile"], @"default");
	XCTAssertEqualObjects(details[@"aws_region"], @"us-west-2");
}

- (void)testSQLiteURLParserSupportsExplicitAWSIAMTypeWithoutAWSQueryParameters
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com:3306/my_database?type=aws_iam"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertFalse(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPAWSIAMConnection");
}

- (void)testSQLiteURLParserDefaultsHostTo127001
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user:db_password@/my_database"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
														 details,
														 &autoConnect,
														 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertTrue(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPTCPIPConnection");
	XCTAssertEqualObjects(details[@"host"], @"127.0.0.1");
	XCTAssertEqualObjects(details[@"user"], @"db_user");
	XCTAssertEqualObjects(details[@"password"], @"db_password");
	XCTAssertEqualObjects(details[@"database"], @"my_database");
}

- (void)testSQLiteURLParserParsesBasicTCPIPURL
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com:3306/my_database"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
														 details,
														 &autoConnect,
														 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertFalse(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPTCPIPConnection");
	XCTAssertEqualObjects(details[@"host"], @"db.example.com");
	XCTAssertEqualObjects(details[@"port"], @3306);
	XCTAssertEqualObjects(details[@"user"], @"db_user");
	XCTAssertEqualObjects(details[@"database"], @"my_database");
	XCTAssertNil(details[@"password"]);
}

- (void)testSQLiteURLParserEmptyPasswordVsNoPasswordAutoConnect
{
	NSURL *emptyPasswordURL = [NSURL URLWithString:@"sqlite://db_user:@db.example.com:3306/my_database"];
	NSMutableDictionary *emptyPasswordDetails = [NSMutableDictionary dictionary];
	BOOL emptyPasswordAutoConnect = NO;
	NSArray<NSString *> *emptyPasswordInvalidParameters = nil;

	BOOL emptyPasswordParsed = SPExtractConnectionDetailsFromSQLiteURL(emptyPasswordURL,
																	  emptyPasswordDetails,
																	  &emptyPasswordAutoConnect,
																	  &emptyPasswordInvalidParameters);

	XCTAssertTrue(emptyPasswordParsed);
	XCTAssertTrue(emptyPasswordAutoConnect);
	XCTAssertEqual(emptyPasswordInvalidParameters.count, 0);
	XCTAssertEqualObjects(emptyPasswordDetails[@"password"], @"");

	NSURL *noPasswordURL = [NSURL URLWithString:@"sqlite://db_user@db.example.com:3306/my_database"];
	NSMutableDictionary *noPasswordDetails = [NSMutableDictionary dictionary];
	BOOL noPasswordAutoConnect = NO;
	NSArray<NSString *> *noPasswordInvalidParameters = nil;

	BOOL noPasswordParsed = SPExtractConnectionDetailsFromSQLiteURL(noPasswordURL,
																   noPasswordDetails,
																   &noPasswordAutoConnect,
																   &noPasswordInvalidParameters);

	XCTAssertTrue(noPasswordParsed);
	XCTAssertFalse(noPasswordAutoConnect);
	XCTAssertEqual(noPasswordInvalidParameters.count, 0);
	XCTAssertNil(noPasswordDetails[@"password"]);
}

- (void)testSQLiteURLParserSupportsExplicitSocketType
{
	NSURL *url = [NSURL URLWithString:@"sqlite://root@localhost/my_database?type=socket&socket=%2Ftmp%2Fsqlite.sock"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertFalse(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPSocketConnection");
	XCTAssertEqualObjects(details[@"socket"], @"/tmp/sqlite.sock");
	XCTAssertEqualObjects(details[@"database"], @"my_database");
}

- (void)testSQLiteURLParserInfersSocketTypeFromSocketQueryParameter
{
	NSURL *url = [NSURL URLWithString:@"sqlite://root@localhost/my_database?socket=%2FUsers%2Fjason%2FLibrary%2FContainers%2Fnet-zgia.rowpen%2FData%2Fsqlite.sock"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertFalse(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPSocketConnection");
	XCTAssertEqualObjects(details[@"socket"], @"/Users/jason/Library/Containers/net-zgia.rowpen/Data/sqlite.sock");
}

- (void)testSQLiteURLParserPrefersSocketTypeWhenSocketAndSSHIndicatorsAreBothPresent
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@localhost/my_database?socket=%2Ftmp%2Fsqlite.sock&ssh_host=ssh.example.com"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
														 details,
														 &autoConnect,
														 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertFalse(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPSocketConnection");
	XCTAssertEqualObjects(details[@"socket"], @"/tmp/sqlite.sock");
	XCTAssertEqualObjects(details[@"ssh_host"], @"ssh.example.com");
}

- (void)testSQLiteURLParserDecodesQueryValuesOnlyOnce
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com/my_database?type=aws_iam&aws_profile=default%2525profile"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
														 details,
														 &autoConnect,
														 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPAWSIAMConnection");
	XCTAssertEqualObjects(details[@"aws_profile"], @"default%25profile");
}

- (void)testSQLiteURLParserRejectsInvalidConnectionTypeParameter
{
	NSURL *url = [NSURL URLWithString:@"sqlite://root:secret@127.0.0.1:3306/my_database?type=banana"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertFalse(parsed);
	XCTAssertTrue([invalidParameters containsObject:@"type"]);
}

- (void)testSQLiteURLParserPreservesSSHInference
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user:db_password@127.0.0.1:3306/my_database?ssh_host=ssh.example.com&ssh_port=22&ssh_user=ssh_user"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertTrue(autoConnect);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPSSHTunnelConnection");
	XCTAssertEqualObjects(details[@"ssh_host"], @"ssh.example.com");
	XCTAssertEqualObjects(details[@"ssh_port"], @"22");
	XCTAssertEqualObjects(details[@"ssh_user"], @"ssh_user");
}

- (void)testSQLiteURLParserRespectsExplicitTCPIPType
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com:3306/my_database?type=tcpip&ssh_host=ssh.example.com&aws_profile=production"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url,
													 details,
													 &autoConnect,
													 &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[@"type"], @"SPTCPIPConnection");
}

- (void)testSQLiteURLParserAcceptsEnableCleartextPluginTrue
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com/my_database?enable_cleartext_plugin=1"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url, details, &autoConnect, &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertEqual(invalidParameters.count, 0);
	// Stored under the favorite plist key so -setState:fromFile: applies it.
	XCTAssertEqualObjects(details[SPFavoriteEnableClearTextPluginKey], @YES);
	// Raw URL-style key must not leak through.
	XCTAssertNil(details[@"enable_cleartext_plugin"]);
}

- (void)testSQLiteURLParserAcceptsEnableCleartextPluginFalse
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com/my_database?enable_cleartext_plugin=0"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url, details, &autoConnect, &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[SPFavoriteEnableClearTextPluginKey], @NO);
}

- (void)testSQLiteURLParserAcceptsEnableCleartextPluginTruthyString
{
	// NSString -boolValue is YES for "1"-"9", "Y", "y", "T", "t".
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com/my_database?enable_cleartext_plugin=true"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url, details, &autoConnect, &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[SPFavoriteEnableClearTextPluginKey], @YES);
}

- (void)testSQLiteURLParserAcceptsGetServerPublicKey
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com/my_database?get_server_public_key=1"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url, details, &autoConnect, &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[SPFavoriteRequestServerPublicKeyKey], @YES);
	XCTAssertNil(details[@"get_server_public_key"]);
}

- (void)testSQLiteURLParserAcceptsRequestServerPublicKeyAlias
{
	NSURL *url = [NSURL URLWithString:@"sqlite://db_user@db.example.com/my_database?request_server_public_key=true"];
	NSMutableDictionary *details = [NSMutableDictionary dictionary];
	BOOL autoConnect = NO;
	NSArray<NSString *> *invalidParameters = nil;

	BOOL parsed = SPExtractConnectionDetailsFromSQLiteURL(url, details, &autoConnect, &invalidParameters);

	XCTAssertTrue(parsed);
	XCTAssertEqual(invalidParameters.count, 0);
	XCTAssertEqualObjects(details[SPFavoriteRequestServerPublicKeyKey], @YES);
	XCTAssertNil(details[@"request_server_public_key"]);
}

// 0.15 s
- (void)testPerformanceSwizzle{
    // This is an example of a performance test case.
    SASkipUnlessPerformanceTestsEnabled();
    [self measureBlock:^{
        // Put the code you want to measure the time of here.

		int const iterations = 10000;
		for (int i = 0; i < iterations; i++) {
			@autoreleasepool {
				NSURL __unused *tmp2 = [NSURL fileURLWithPath:@"jimmy" isDirectory:NO];
			}
		}
    }];
}

// 0.161 s
- (void)testPerformanceNoSwizzle{
	// This is an example of a performance test case.
	SASkipUnlessPerformanceTestsEnabled();
	[self measureBlock:^{
		// Put the code you want to measure the time of here.

		int const iterations = 10000;
		for (int i = 0; i < iterations; i++) {
			@autoreleasepool {
				NSURL __unused *tmp2 = [NSURL fileURLWithPath:@"jimmy"];
			}
		}
	}];
}

@end
