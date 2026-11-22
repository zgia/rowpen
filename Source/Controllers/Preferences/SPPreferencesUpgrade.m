//
//  SPPreferencesUpgrade.m
//  sequel-pro
//
//  Created by Stuart Connolly (stuconnolly.com) on October 29, 2010.
//  Copyright (c) 2010 Stuart Connolly. All rights reserved.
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

#import "SPPreferencesUpgrade.h"
#import "SPFavoritesController.h"
#import "SPTreeNode.h"
#import "SPFavoriteNode.h"
#import "rowpen-Swift.h"

@implementation SPPreferencesUpgrade

/**
 * Checks the revision number, applies any preference upgrades, and updates to latest revision.
 * Currently uses both lastUsedVersion and LastUsedVersion for <0.9.5 compatibility.
 */
void SPApplyRevisionChanges(void)
{
	NSUInteger currentVersionNumber, recordedVersionNumber = 0;
	
	NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];

	// Get the current bundle version number (the SVN build number) for per-version upgrades
	currentVersionNumber = [[[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleVersion"] integerValue];
	
	// Get the current revision
	if ([prefs objectForKey:SPLastUsedVersion]) {
		recordedVersionNumber = [[prefs objectForKey:SPLastUsedVersion] integerValue];
	}

	// Check if version changed at all
	if (currentVersionNumber != recordedVersionNumber) {
		// Update the prefs revision
		[prefs setObject:[NSNumber numberWithInteger:currentVersionNumber] forKey:SPLastUsedVersion];

		// Inform SPAppController to check installed default Bundles for available updates
		[prefs setObject:@YES forKey:@"doBundleUpdate"];
	}

	// If no recorded version, or current version matches or is less than recorded version, don't show release notes or do version-specific processing
	if (!recordedVersionNumber) {
		return;
	}

    // This is how you add release notes and run specific migration steps
    if (recordedVersionNumber < 20026) {
        //Reset any users that have query editor font set to Monaco to the new default font (menlo) as this has better performance in the query editor
        NSString *monocoFontBytes =  @"040B73747265616D747970656481E803840140848484064E53466F6E741E8484084E534F626A65637400858401691884055B3234635D060000000E000000FFFE4D006F006E00610063006F0000008401660A8401630098019800980086";
        NSData *prefFontValue = [prefs objectForKey:SPCustomQueryEditorFont];
        if(prefFontValue && [[NSString rawByteStringWithData:prefFontValue] isEqualToString:monocoFontBytes]) {
            [prefs removeObjectForKey:SPCustomQueryEditorFont];
            SPLog(@"Reset query editor font setting to default");
        }
    }

}



@end
