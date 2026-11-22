//
//  SPGeneralPreferencePane.m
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

#import "SPGeneralPreferencePane.h"
#import "SPPreferenceController.h"
#import "rowpen-Swift.h"

@implementation SPGeneralPreferencePane

- (IBAction)showGlobalResultFontPanel:(id)sender {
	[(SPPreferenceController *)[[[self view] window] delegate] setFontChangeTarget:SPPrefFontChangeTargetGeneral];

	[[NSFontManager sharedFontManager] setAction:@selector(changeDefaultFont:)];

	NSFontPanel *panel = [[NSFontManager sharedFontManager] fontPanel:YES];
	[panel setPanelFont:[NSUserDefaults getFont] isMultiple:NO];
	
	// Create an accessory view with a system font button
	NSView *accessoryView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 30)];
	NSButton *systemFontButton = [[NSButton alloc] initWithFrame:NSMakeRect(10, 5, 180, 20)];
	[systemFontButton setTitle:NSLocalizedString(@"Use System Font", @"System Font button in font panel")];
	[systemFontButton setBezelStyle:NSBezelStyleRounded];
	[systemFontButton setTarget:self];
	[systemFontButton setAction:@selector(changeDefaultFont:)];
	[systemFontButton setTag:1001];
	[accessoryView addSubview:systemFontButton];
	
	[panel setAccessoryView:accessoryView];
	[panel makeKeyAndOrderFront:self];
}

- (void)changeDefaultFont:(id)sender {
	if ([sender isKindOfClass:[NSControl class]] && [sender tag] == 1001) {
		NSFont *systemFont = [NSUserDefaults getSystemFont];
		[NSUserDefaults saveFont:systemFont];
		
		// Update the font panel to show the system font
		NSFontPanel *panel = [[NSFontManager sharedFontManager] fontPanel:NO];
		if (panel) {
			[panel setPanelFont:systemFont isMultiple:NO];
		}
	}

    [(SPPreferenceController *)[[[self view] window] delegate] changeDefaultFont:nil];
}

#pragma mark -
#pragma mark Public API

/**
 * Updates the displayed font according to the user's preferences.
 */
- (void)updateDisplayedFontName {
	[globalResultFontName setFont:[NSUserDefaults getFont]];
}


#pragma mark -
#pragma mark Preference pane protocol methods

- (NSView *)preferencePaneView
{
	return [self view];
}

- (NSImage *)preferencePaneIcon
{
	if (@available(macOS 11.0, *)) {
		return [NSImage imageWithSystemSymbolName:@"gear" accessibilityDescription:nil];
	} else {
		return [NSImage imageNamed:NSImageNamePreferencesGeneral];
	}
}

- (NSString *)preferencePaneName
{
	return NSLocalizedString(@"General", @"general preference pane name");
}

- (NSString *)preferencePaneIdentifier
{
	return SPPreferenceToolbarGeneral;
}

- (NSString *)preferencePaneToolTip
{
	return NSLocalizedString(@"General Preferences", @"general preference pane tooltip");
}

- (void)preferencePaneWillBeShown
{
	[self updateDisplayedFontName];
}

@end
