/*

MyOpenGLView.m

Oolite
Copyright (C) 2004-2013 Giles C Williams and contributors

This program is free software; you can redistribute it and/or
modify it under the terms of the GNU General Public License
as published by the Free Software Foundation; either version 2
of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program; if not, write to the Free Software
Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston,
MA 02110-1301, USA.

*/

#import "MyOpenGLView.h"
#import "GameController.h"
#import "GuiDisplayGen.h"
#import "MyOpenGLView+Input.h"
#import "NSFileManagerOOExtensions.h" // to find savedir
#import "OOCollectionExtractors.h" // for splash screen settings
#import "OOConstToString.h"
#import "OOFullScreenController.h"
#import "OOGraphicsResetManager.h"
#import "OOSDLJoystickManager.h"
#import "OOSound.h"
#import "PlanetEntity.h"
#import "PlayerEntity.h"
#import "ResourceManager.h"
#import "Universe.h"
#import "png.h"
#include <SDL3/SDL_clipboard.h>
#include <SDL3/SDL_init.h>
#include <SDL3/SDL_timer.h>
#if OO_RENDERER_SDL_GPU
#import "OOHLSLCompiler.h"
#import "OORendererSDLGPU.h"
#include <SDL3/SDL_gpu.h>
#include <SDL3/SDL_hints.h>
#endif

#define STB_IMAGE_WRITE_IMPLEMENTATION
#import "OOFixedFunction.h"
#import "OOGLStateCompat.h"
#import "OOImmediateMode.h"
#import "OOOpenGLMatrixManager.h"
#import "OORenderPass.h"
#import "OORendererTexture.h"
#import "stb_image_write.h"

#define kOOLogUnconvertedNSLog @"unclassified.MyOpenGLView"

extern int SaveEXRSnapshot(const char* outfilename, int width, int height, const float* rgb);

#include <ctype.h>

#if OOLITE_HDR
/*  One channel of an HDR frame, as the PNG beside the HDR snapshot shows it:
    scaled so paper white is 1.0, highlights above 0.8 rolled off smoothly
    towards 1.0 rather than clipped, then sRGB-encoded.
*/
static uint8_t SDRByteFromHDR(float value, float scale)
{
    const float knee = 0.8f;
    float x = value * scale;
    if (x > knee)
        x = knee + (1.0f - knee) * (1.0f - expf(-(x - knee) / (1.0f - knee)));
    if (!(x > 0.0f))
        return 0;
    float encoded = x <= 0.0031308f ? 12.92f * x : 1.055f * powf(x, 1.0f / 2.4f) - 0.055f;
    return (uint8_t)fminf(255.0f, encoded * 255.0f + 0.5f);
}
#endif

@interface MyOpenGLView (OOPrivate)

@end

@implementation MyOpenGLView

- (SDL_DisplayID)getDisplayId
{
    SDL_DisplayID displayId = 0;
    if (window) {
        displayId = SDL_GetDisplayForWindow(window);
    } else {
        int displayCount;
        SDL_DisplayID* displayIds = SDL_GetDisplays(&displayCount);
        if (displayIds) {
            displayId = displayIds[0];
        } else {
            OOLog(@"sdl.display_id", @"Could not get list of displays. Error was: %s", SDL_GetError());
        }
        SDL_free(displayIds);
    }
    return displayId;
}

- (NSMutableDictionary*)getNativeSize
{
    NSMutableDictionary* mode = [[NSMutableDictionary alloc] init];
    int nativeDisplayWidth = 1024;
    int nativeDisplayHeight = 768;

    SDL_DisplayID displayId = [self getDisplayId];
    SDL_Rect boundsRect;
    if (displayId && SDL_GetDisplayUsableBounds(displayId, &boundsRect)) {
        nativeDisplayWidth = boundsRect.w;
        nativeDisplayHeight = boundsRect.h;
        OOLog(@"display.mode.list.native", @"Native display resolution detected: %d x %d", nativeDisplayWidth, nativeDisplayHeight);
    } else {
        OOLog(@"display.mode.list.native.failed", @"%@", @"SDL_GetWMInfo failed, defaulting to 1024x768 for native size");
    }

    [mode setValue:[NSNumber numberWithInt:nativeDisplayWidth] forKey:kOODisplayWidth];
    [mode setValue:[NSNumber numberWithInt:nativeDisplayHeight] forKey:kOODisplayHeight];
    [mode setValue:[NSNumber numberWithInt:0] forKey:kOODisplayRefreshRate];

    return [mode autorelease];
}

- (NSString*)getWindowCaption
{
    NSString* caption = [NSString stringWithFormat:@"Oolite v%@ by %@ - %@", @OO_VERSION_FULL, @OO_BUILDER, @OO_BUILD_DATE];
    return [[caption retain] autorelease];
}

- (void)createWindowWithSize:(NSSize)size
{
    NSUserDefaults* prefs = [NSUserDefaults standardUserDefaults];

    OOLog(@"display.initGL", @"Trying %d-bpcc, 24-bit depth buffer", bitsPerColorComponent);
    if (bitsPerColorComponent > 8) {
        SDL_GL_SetAttribute(SDL_GL_FLOATBUFFERS, 1);
        _hdrOutput = YES;
    } else {
        SDL_GL_SetAttribute(SDL_GL_RED_SIZE, bitsPerColorComponent);
        SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, bitsPerColorComponent);
        SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, bitsPerColorComponent);
        SDL_GL_SetAttribute(SDL_GL_ALPHA_SIZE, bitsPerColorComponent);
        _hdrOutput = NO;
    }
    SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE, 24);
    SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER, 1);

    /* Multisampling significantly improves graphics quality with
     * basically no extra programming effort on our part, especially
     * for curved surfaces like the planet, but is also expensive - in
     * the worst case the entire scene must be rendered four
     * times. For now it can be a hidden setting. If early testing
     * doesn't give any problems (other than speed on low-end graphics
     * cards) a game options entry might be useful. - CIM, 24 Aug 2013*/

    if ([prefs oo_boolForKey:@"anti-aliasing" defaultValue:NO]) {
        SDL_GL_SetAttribute(SDL_GL_MULTISAMPLEBUFFERS, 1);
        SDL_GL_SetAttribute(SDL_GL_MULTISAMPLESAMPLES, 4);
    }

    NSString* windowCaption = [self getWindowCaption];
#if OO_RENDERER_SDL_GPU
    Uint32 windowFlags = SDL_WINDOW_BORDERLESS | SDL_WINDOW_HIGH_PIXEL_DENSITY;
#else
    Uint32 windowFlags = SDL_WINDOW_OPENGL | SDL_WINDOW_BORDERLESS | SDL_WINDOW_HIGH_PIXEL_DENSITY;
    if (glContext) {
        // Game window replacing the splash window: create it hidden with its final
        // decorations so it is mapped only once (see endSplashScreen).
        windowFlags = SDL_WINDOW_OPENGL | SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIDDEN | SDL_WINDOW_HIGH_PIXEL_DENSITY;
    }
#endif

    // Define modern SDL3 properties for window configuration
    SDL_PropertiesID props = SDL_CreateProperties();
    SDL_SetStringProperty(props, SDL_PROP_WINDOW_CREATE_TITLE_STRING, [windowCaption UTF8String]);
    SDL_SetNumberProperty(props, SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, size.width);
    SDL_SetNumberProperty(props, SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, size.height);
    SDL_SetNumberProperty(props, SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER, windowFlags);

    // Explicit centering properties setup for SDL3
    SDL_SetNumberProperty(props, SDL_PROP_WINDOW_CREATE_X_NUMBER, SDL_WINDOWPOS_CENTERED);
    SDL_SetNumberProperty(props, SDL_PROP_WINDOW_CREATE_Y_NUMBER, SDL_WINDOWPOS_CENTERED);

    window = SDL_CreateWindowWithProperties(props);
    if (!window) {
        OOLog(@"display.initGL", @"%@", @"Trying 8-bpcc, 24-bit depth buffer");
        SDL_GL_SetAttribute(SDL_GL_FLOATBUFFERS, 0);
        SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
        SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
        SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);
        SDL_GL_SetAttribute(SDL_GL_ALPHA_SIZE, 8);
        SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE, 24);
        window = SDL_CreateWindowWithProperties(props);
        _hdrOutput = NO;
    }

    if (!window) {
        OOLog(@"display.initGL", @"%@", @"Trying 5-bpcc, 16-bit depth buffer");
        SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 5);
        SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 5);
        SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 5);
        SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE, 16);
        // and if it's this bad, forget even trying to multisample!
        SDL_GL_SetAttribute(SDL_GL_MULTISAMPLEBUFFERS, 0);
        SDL_GL_SetAttribute(SDL_GL_MULTISAMPLESAMPLES, 0);
        window = SDL_CreateWindowWithProperties(props);
    }

    // Clean up properties block
    SDL_DestroyProperties(props);

    if (!window) {
        const char* errStr = SDL_GetError();
        OOLogERR(@"display.mode.error", @"Could not create window: %s", errStr);
        exit(1);
    }
#if !OO_RENDERER_SDL_GPU
    if (glContext) {
        // Keep the splash screen's context (and its textures); the GL attributes are unchanged,
        // so the new window's pixel format matches.
        if (!SDL_GL_MakeCurrent(window, glContext)) {
            OOLog(@"sdl.create_context", @"Could not make OpenGL context current: %s", SDL_GetError());
            exit(1);
        }
    } else {
        glContext = SDL_GL_CreateContext(window);
    }
    if (!glContext) {
        OOLog(@"sdl.create_context", @"%@", @"Could not create OpenGL context");
        exit(1);
    }
#else
    // No GL at all: everything draws through the SDL_GPU backend.
#ifndef NDEBUG
    bool gpuDebug = true;
#else
    bool gpuDebug = false;
#endif
    /*  SDL prefers Direct3D 12 to Vulkan, but the D3D12 path (the translator's
        HLSL, compiled by Windows' own D3DCompile) is the less tested one. So
        DXBC is only offered when SDL_GPU_DRIVER=direct3d12 asks for it, or
        when there's no Vulkan device to be had.
    */
    SDL_GPUShaderFormat shaderFormats = SDL_GPU_SHADERFORMAT_MSL | SDL_GPU_SHADERFORMAT_SPIRV;
    const char* requestedDriver = SDL_GetHint(SDL_HINT_GPU_DRIVER);
    bool d3d12Requested = requestedDriver != NULL && SDL_strcasecmp(requestedDriver, "direct3d12") == 0;
    if (d3d12Requested && OOHLSLCompilerAvailable())
        shaderFormats |= SDL_GPU_SHADERFORMAT_DXBC;
    gpuDevice = SDL_CreateGPUDevice(shaderFormats, gpuDebug, NULL);
    if (gpuDevice == NULL && !(shaderFormats & SDL_GPU_SHADERFORMAT_DXBC) && OOHLSLCompilerAvailable()) {
        OOLog(@"display.gpu", @"No SDL_GPU device for SPIR-V (%s); trying Direct3D 12.", SDL_GetError());
        gpuDevice = SDL_CreateGPUDevice(shaderFormats | SDL_GPU_SHADERFORMAT_DXBC, gpuDebug, NULL);
    }
    if (gpuDevice == NULL || !SDL_ClaimWindowForGPUDevice(gpuDevice, window)) {
        OOLogERR(@"display.gpu", @"Could not set up SDL_GPU: %s", SDL_GetError());
        exit(1);
    }
    SDL_GPUPresentMode presentMode = SDL_GPU_PRESENTMODE_VSYNC;
    if (!vSyncPreference) {
        presentMode = SDL_WindowSupportsGPUPresentMode(gpuDevice, window, SDL_GPU_PRESENTMODE_IMMEDIATE) ? SDL_GPU_PRESENTMODE_IMMEDIATE
                                                                                                         : SDL_GPU_PRESENTMODE_MAILBOX;
        if (!SDL_WindowSupportsGPUPresentMode(gpuDevice, window, presentMode))
            presentMode = SDL_GPU_PRESENTMODE_VSYNC;
    }
    /*  HDR: an extended linear (scRGB) FP16 swapchain, which is what the
        HDR final shader writes. Where the window can't have one, carry on in SDR.
    */
    SDL_GPUSwapchainComposition composition = SDL_GPU_SWAPCHAINCOMPOSITION_SDR;
    if (_hdrOutput) {
        if (SDL_WindowSupportsGPUSwapchainComposition(gpuDevice, window, SDL_GPU_SWAPCHAINCOMPOSITION_HDR_EXTENDED_LINEAR)) {
            composition = SDL_GPU_SWAPCHAINCOMPOSITION_HDR_EXTENDED_LINEAR;
            SDL_PropertiesID windowProperties = SDL_GetWindowProperties(window);
            OOLog(@"display.gpu", @"HDR output: extended linear swapchain; SDR white level %.2f, headroom %.2f.",
                SDL_GetFloatProperty(windowProperties, SDL_PROP_WINDOW_SDR_WHITE_LEVEL_FLOAT, 1.0f),
                SDL_GetFloatProperty(windowProperties, SDL_PROP_WINDOW_HDR_HEADROOM_FLOAT, 1.0f));
        } else {
            OOLogWARN(@"display.gpu", @"%@", @"HDR was requested, but this window can't have an HDR swapchain; using SDR.");
            _hdrOutput = NO;
        }
    }
    SDL_SetGPUSwapchainParameters(gpuDevice, window, composition, presentMode);
    OORendererSDLGPUSetHDR(_hdrOutput);
    int gpuWidth, gpuHeight;
    SDL_GetWindowSizeInPixels(window, &gpuWidth, &gpuHeight);
    if (!OORendererSDLGPUInit(gpuDevice, (unsigned)gpuWidth, (unsigned)gpuHeight)) {
        OOLogERR(@"display.gpu", @"Could not start the SDL_GPU renderer: %s", SDL_GetError());
        exit(1);
    }
    OOLog(@"display.gpu", @"Rendering with SDL_GPU (%s), present mode %d.", SDL_GetGPUDeviceDriver(gpuDevice), (int)presentMode);
#endif
#if !OOLITE_MAC_OS_X && !OO_RENDERER_SDL_GPU
    // On macOS a window surface replaces the OpenGL drawable, so it must not be created there.
    SDL_Surface* surface = SDL_GetWindowSurface(window);
    if (!SDL_SetSurfaceColorspace(surface, SDL_COLORSPACE_SRGB_LINEAR)) {
        OOLogWARN(@"sdl.use_edr_surface", @"%@ %s", @"Failed to set SDR linear surface - falling back to SDR. Error was:", SDL_GetError());
        SDL_SetSurfaceColorspace(surface, SDL_COLORSPACE_SRGB);
    }
#endif
#if !OO_RENDERER_SDL_GPU
    // Every window shares the single glContext, which owns Universe's GL objects (VAOs, FBOs,
    // shaders). SDL_GetWindowSurface() may create an internal GL renderer context for the window
    // and leave it current, so make glContext current again before any GL call.
    if (!SDL_GL_MakeCurrent(window, glContext)) {
        OOLog(@"sdl.create_context", @"Could not make OpenGL context current: %s", SDL_GetError());
        exit(1);
    }
#endif

#if OOLITE_WINDOWS
    // capture the window handle for later (only needed for ugly hack later when transitioning between
    // full screen and window). Don't use anywhere else.
    SDL_PropertiesID windowPropertiesId = SDL_GetWindowProperties(window);
    windowHandle = SDL_GetPointerProperty(windowPropertiesId, SDL_PROP_WINDOW_WIN32_HWND_POINTER, NULL);
    if (!windowHandle) {
        OOLog(@"sdl.window_handle", @"%@", @"Failed to retrieve window handle");
        exit(1);
    }

    atDesktopResolution = YES;

#endif // OOLITE_WINDOWS

#if !OOLITE_MAC_OS_X
    // On macOS SDL would set this 32x32 image as the Dock icon, replacing the bundle's
    // high-resolution oolite-icon.icns.
    NSString* imagesDir = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"Images"];
    SDL_Surface* icon = SDL_LoadBMP([[imagesDir stringByAppendingPathComponent:@"WMicon.bmp"] UTF8String]);

    if (icon != NULL) {
        const SDL_PixelFormatDetails* pixelFormat = SDL_GetPixelFormatDetails(icon->format);
        const SDL_Palette* palette = SDL_GetSurfacePalette(icon);
        Uint32 colorkey = SDL_MapRGB(pixelFormat, palette, 128, 0, 128);
        SDL_SetSurfaceColorKey(icon, YES, colorkey);
        SDL_SetWindowIcon(window, icon);
    }
    SDL_DestroySurface(icon);
#endif

    _colorSaturation = 1.0f;

#if OOLITE_HDR
    _hdrMaxBrightness = [prefs oo_floatForKey:@"hdr-max-brightness" defaultValue:1000.0f];
    _hdrPaperWhiteBrightness = [prefs oo_floatForKey:@"hdr-paperwhite-brightness" defaultValue:200.0f];
    _hdrToneMapper = OOHDRToneMapperFromString([prefs oo_stringForKey:@"hdr-tone-mapper" defaultValue:@"OOHDR_TONEMAPPER_ACES_APPROX"]);
#endif

    _sdrToneMapper = OOSDRToneMapperFromString([prefs oo_stringForKey:@"sdr-tone-mapper" defaultValue:@"OOSDR_TONEMAPPER_ACES"]);

#if OO_RENDERER_SDL_GPU
    // The present mode, above.
#elif OOLITE_MAC_OS_X
    SDL_GL_SetSwapInterval(vSyncPreference ? 1 : 0);
#else
    SDL_SetWindowSurfaceVSync(window, vSyncPreference);
#endif
    OOLog(@"display.initGL", @"V-Sync %@requested.", vSyncPreference ? @"" : @"not ");

#if !OO_RENDERER_SDL_GPU // there is no GL drawable to describe
    int testAttrib = -1;
    OOLog(@"display.initGL", @"%@", @"Achieved color / depth buffer sizes (bits):");
    SDL_GL_GetAttribute(SDL_GL_RED_SIZE, &testAttrib);
    OOLog(@"display.initGL", @"Red: %d", testAttrib);
    SDL_GL_GetAttribute(SDL_GL_GREEN_SIZE, &testAttrib);
    OOLog(@"display.initGL", @"Green: %d", testAttrib);
    SDL_GL_GetAttribute(SDL_GL_BLUE_SIZE, &testAttrib);
    OOLog(@"display.initGL", @"Blue: %d", testAttrib);
    SDL_GL_GetAttribute(SDL_GL_ALPHA_SIZE, &testAttrib);
    OOLog(@"display.initGL", @"Alpha: %d", testAttrib);
    SDL_GL_GetAttribute(SDL_GL_DEPTH_SIZE, &testAttrib);
    OOLog(@"display.initGL", @"Depth Buffer: %d", testAttrib);

    SDL_GL_GetAttribute(SDL_GL_FLOATBUFFERS, &testAttrib);
    OOLog(@"display.initGL", @"Pixel type is float : %d", testAttrib);
#endif

    SDL_PixelFormat format = SDL_GetWindowPixelFormat(window);
    OOLog(@"display.initGL", @"Window Pixel Format: %s", SDL_GetPixelFormatName(format));

    // Verify V-sync successfully set - report it if not

    int hasVsync = 1;
#if OO_RENDERER_SDL_GPU
    if (0) {
#elif OOLITE_MAC_OS_X
    if (vSyncPreference && (!SDL_GL_GetSwapInterval(&hasVsync) || !hasVsync)) {
#else
    if (vSyncPreference && (!SDL_GetWindowSurfaceVSync(window, &hasVsync) || !hasVsync)) {
#endif
        OOLogWARN(@"display.initGL", @"Could not enable V-Sync. Please check that your graphics driver supports the %@_swap_control extension.",
            OOLITE_WINDOWS ? @"WGL_EXT" : @"[GLX_SGI/GLX_MESA]");
    } else {
        OOLog(@"display.initGL", @"%@", @"V-Sync set");
    }

    int width, height;
    SDL_GetWindowSizeInPixels(window, &width, &height);
    bounds.size.width = width;
    bounds.size.height = height;

    return;
}

- (id)init
{
    self = [super init];

    NSString* cmdLineArgsStr = @"Startup command: ";

    // SDL splash screen  settings

    NSUserDefaults* prefs = [NSUserDefaults standardUserDefaults];
    showSplashScreen = [prefs oo_boolForKey:@"splash-screen" defaultValue:YES];
    vSyncPreference = [prefs oo_boolForKey:@"v-sync" defaultValue:YES];
    bitsPerColorComponent = [prefs oo_boolForKey:@"hdr" defaultValue:NO] ? 16 : 8;

    NSArray* arguments = nil;
    NSEnumerator* argEnum = nil;
    NSString* arg = nil;
    BOOL noSplashArgFound = NO;

    [self initKeyMappingData];

    // preload the printscreen key into our translation array because SDLK_PRINTSCREEN isn't available
    scancode2Unicode[55] = gvPrintScreenKey;

    arguments = [[NSProcessInfo processInfo] arguments];

    // scan for splash screen overrides: -nosplash || --nosplash , -splash || --splash
    // scan for V-sync disabling overrides: -novsync || --novsync
    for (argEnum = [arguments objectEnumerator]; (arg = [argEnum nextObject]);) {
        if ([arg isEqual:@"-nosplash"] || [arg isEqual:@"--nosplash"]) {
            showSplashScreen = NO;
            noSplashArgFound = YES; // -nosplash always trumps -splash
        } else if (([arg isEqual:@"-splash"] || [arg isEqual:@"--splash"]) && !noSplashArgFound) {
            showSplashScreen = YES;
        }

        // if V-sync is disabled at the command line, override the defaults file
        if ([arg isEqual:@"-novsync"] || [arg isEqual:@"--novsync"])
            vSyncPreference = NO;

        if ([arg isEqual:@"-hdr"])
            bitsPerColorComponent = 16;

        // build the startup command string so that we can log it
        cmdLineArgsStr = [cmdLineArgsStr stringByAppendingFormat:@"%@ ", arg];
    }

    OOLog(@"process.args", @"%@", cmdLineArgsStr);

#if OOLITE_SPEECH_SYNTH
#if OOLITE_ESPEAK
    if (!SDL_getenv("ESPEAK_DATA_PATH")) {
        espeak_Initialize(AUDIO_OUTPUT_PLAYBACK, 100, [[ResourceManager builtInPath] UTF8String], 0);
    } else {
        espeak_Initialize(AUDIO_OUTPUT_PLAYBACK, 100, NULL, 0);
    }
#endif
#endif

    matrixManager = [[OOOpenGLMatrixManager alloc] init];

    // TODO: This code up to and including stickHandler really ought
    // not to be in this class.
    OOLog(@"sdl.init", @"%@", @"initialising SDL");
    if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_JOYSTICK | SDL_INIT_GAMEPAD)) {
        OOLog(@"sdl.init.failed", @"Unable to init SDL: %s\n", SDL_GetError());
        [self dealloc];
        return nil;
    }

    [self populateFullScreenModelist];

    // Find what the full screen and windowed settings are.
    fullScreen = NO;
    currentSize = 0;
    [self loadWindowSize];
    [self loadFullscreenSettings];

    // Set up the drawing surface's dimensions.
    firstScreen = (fullScreen) ? [self modeAsSize:currentSize] : currentWindowSize;
    viewSize = firstScreen; // viewSize must be set prior to splash screen initialization

    [OOJoystickManager setStickHandlerClass:[OOSDLJoystickManager class]];
    // end TODO

    [OOSound setUp];
    if (![OOSound isSoundOK])
        OOLog(@"sound.init", @"%@", @"Sound system disabled.");

    grabMouseStatus = NO;

    OOLog(@"display.mode.list", @"%@", @"CREATING MODE LIST");

    if (!showSplashScreen) {
        // blank the surface / go to fullscreen
        [self initialiseGLWithSize:firstScreen];
    }

    [self autoShowMouse];

    virtualJoystickPosition = NSMakePoint(0.0, 0.0);
    mouseWarped = NO;

    _mouseVirtualStickSensitivityFactor = OOClamp_0_1_f([prefs oo_floatForKey:@"mouse-flight-sensitivity" defaultValue:0.95f]);
    // ensure no chance of a divide by zero later on
    if (_mouseVirtualStickSensitivityFactor < 0.005f)
        _mouseVirtualStickSensitivityFactor = 0.005f;

    typedString = [[NSMutableString alloc] initWithString:@""];
    allowingStringInput = gvStringInputNo;
    isAlphabetKeyDown = NO;

    timeIntervalAtLastClick = timeSinceLastMouseWheel = [NSDate timeIntervalSinceReferenceDate];

    _mouseWheelDelta = 0.0f;

    return self;
}

- (void)endSplashScreen
{
#if OOLITE_WINDOWS
    // we need to get through here even if splash screen has not
    // been shown - this method also prepares the main game window
    if ([self hdrOutput] && ![self isOutputDisplayHDREnabled]) {
        if (MessageBox(NULL, "No primary display in HDR mode was detected.\n\n"
                             "If you continue, graphics will not be rendered as intended.\n"
                             "Click OK to launch anyway, or Cancel to exit.",
                "oolite.exe - HDR requested",
                MB_OKCANCEL | MB_ICONWARNING)
            == IDCANCEL) {
            [gameController exitAppWithContext:@"Cancel selected on no-HDR confirmation dialog"];
        }
    }

#endif
#if OO_RENDERER_SDL_GPU
    // The SDL_GPU device and swapchain belong to the window, so it is resized in place, not replaced.
    BOOL replaceSplashWindow = NO;
#else
    BOOL replaceSplashWindow = showSplashScreen && !fullScreen && window && glContext;
#endif
    if (!replaceSplashWindow) {
        SDL_SetWindowResizable(window, true);
        SDL_SetWindowBordered(window, true);
    }
    if (!showSplashScreen)
        return;

    if (fullScreen) {
        SDL_SetWindowFullscreen(window, true);
    } else if (!replaceSplashWindow) {
        SDL_HideWindow(window);
        SDL_SetWindowFullscreen(window, false);
        SDL_SetWindowSize(window, firstScreen.width, firstScreen.height);
        SDL_SetWindowPosition(window, SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED);
        SDL_ShowWindow(window);
    } else {
        // Some window managers (e.g. Marco) leave the borderless splash window unframed
        // after it gains a border, and some (e.g. Mutter under XWayland) drop its focus.
        // Replace it with a new window that has its final size, border and centred
        // position before it is mapped. The splash window is destroyed before the new one
        // is shown, so no other Oolite window holds focus when the new one is mapped.
        SDL_Window* previousWindow = window; // the window in use so far, which showed the splash
        window = NULL;
        [self createWindowWithSize:firstScreen];
        SDL_DestroyWindow(previousWindow);
        // createWindowWithSize: left glContext current, and SDL_DestroyWindow does not destroy
        // it. But destroying the old window frees the GL context of its SDL framebuffer renderer,
        // which SDL makes current and then releases, so no context is current afterwards.
        // Rebind glContext before anything draws.
        if (!SDL_GL_MakeCurrent(window, glContext)) {
            OOLog(@"sdl.create_context", @"Could not make OpenGL context current: %s", SDL_GetError());
            exit(1);
        }
        SDL_ShowWindow(window);
    }

    /* MKW 2011.11.11
     * Eat all SDL events to gobble up any resize events while the
     * splash-screen was visible.  They affected the main window after 1.74.
     * TODO: should really process SDL events while showing the splash-screen

    int numEvents = 0;
    */
    SDL_Event dummyEvent;
    while (SDL_PollEvent(&dummyEvent)) {
        /* Do nothing; the below is for development info
        numEvents++;
        OOLog(@"display.splash", @"Suppressed splash-screen event %d: %d ", numEvents, dummyEvent.type);
        */
    }

    [self initialiseGLWithSize:firstScreen];
    [self updateScreen];
    [self autoShowMouse];
}

- (void)presentFrame
{
#if OO_RENDERER_SDL_GPU
    OORendererSDLGPUPresent(window);
#else
    SDL_GL_SwapWindow(window);
#endif
}

- (void)updateGLSize:(NSSize)size
{
    bounds.size = size;
    viewSize = size;
#if OO_RENDERER_SDL_GPU
    OORendererSDLGPUResize((unsigned)size.width, (unsigned)size.height);
#endif

    if (bounds.size.width / bounds.size.height > 4.0 / 3.0) {
        display_z = 480.0 * bounds.size.width / bounds.size.height;
        x_offset = 240.0 * bounds.size.width / bounds.size.height;
        y_offset = 240.0;
    } else {
        display_z = 640.0;
        x_offset = 320.0;
        y_offset = 320.0 * bounds.size.height / bounds.size.width;
    }

    float ratio = 0.5;
    float aspect = bounds.size.height / bounds.size.width;

    OOGLViewport(0, 0, bounds.size.width, bounds.size.height);
    OOGLResetProjection();
    OOGLFrustum(-ratio, ratio, -aspect * ratio, aspect * ratio, 1.0, MAX_CLEAR_DEPTH);
}

- (void)setUpBasicOpenGLStateWithSize
{
    OOOpenGLExtensionManager* extMgr = [OOOpenGLExtensionManager sharedManager];

    OORendererSetClearColor(0.0, 0.0, 0.0, 0.0);
    OORendererSetClearDepth(1.0);
    OORendererBeginPass(&(OORenderPassDescriptor) { .target = kOORenderTargetCurrent, .colorLoad = kOOLoadClear, .depthLoad = kOOLoadClear });
    OORendererEndPass();
    OOGLDepthFunc(GL_LESS); // depth buffer

    if (UNIVERSE) {
        [UNIVERSE setLighting];
    } else {
        GLfloat black[4] = { 0.0, 0.0, 0.0, 1.0 };
        GLfloat white[] = { 1.0, 1.0, 1.0, 1.0 };
        GLfloat stars_ambient[] = { 0.25, 0.2, 0.25, 1.0 };

        OORendererSetLightColor(1, kOOLightAmbient, black);
        OORendererSetLightColor(1, kOOLightSpecular, white);
        OORendererSetLightColor(1, kOOLightDiffuse, white);
        OOGLSetLightPosition(1, black);
        OORendererSetLightModelAmbient(stars_ambient);
    }

    if ([extMgr usePointSmoothing]) {
        OOGLEnable(GL_POINT_SMOOTH);
    }

    if ([extMgr useLineSmoothing]) {
        OOGLEnable(GL_LINE_SMOOTH);
    }

    OOGLDisable(GL_NORMALIZE);
    OOGLDisable(GL_RESCALE_NORMAL);

    OORendererSetLightModelSeparateSpecular(true);
}

- (void)initialiseGLWithSize:(NSSize)v_size
{
    if (!window) {
        [self createWindowWithSize:v_size];
    }

    viewSize = v_size;

    OOLog(@"display.initGL", @"Requested a new surface of %d x %d, %@.", (int)viewSize.width, (int)viewSize.height,
        (fullScreen ? @"fullscreen" : @"windowed"));

    [self presentFrame]; // clear the buffer before resize

    SDL_SetWindowFullscreen(window, fullScreen);

    if (!fullScreen) {
        SDL_SetWindowSize(window, viewSize.width, viewSize.height);
        SDL_SetWindowBordered(window, YES);
    }
#if OOLITE_WINDOWS
    else // Hack for Windows SDL3 pause issue: https://github.com/libsdl-org/SDL/issues/12791
    { // Occurs on some systems eg. when going fullscreen -> window or vice versa
        LONG currentWindowStyle = GetWindowLong(windowHandle, GWL_STYLE);
        currentWindowStyle &= ~WS_POPUP;
        SetWindowLong(windowHandle, GWL_STYLE, currentWindowStyle);
    }
#endif

    int pixelWidth, pixelHeight;
    SDL_GetWindowSizeInPixels(window, &pixelWidth, &pixelHeight);

    [self updateGLSize:NSMakeSize(pixelWidth, pixelHeight)];

    OOLog(@"display.initGL",
        @"Created a new surface of %d x %d, %@.",
        (int)viewSize.width,
        (int)viewSize.height,
        (fullScreen ? @"fullscreen" : @"windowed"));

    [self autoShowMouse];

    [self setUpBasicOpenGLStateWithSize];

    [self presentFrame];

    squareX = 0.0f;
}

- (void)dealloc
{
    if (typedString)
        [typedString release];

    if (screenSizes)
        [screenSizes release];

#if OO_RENDERER_SDL_GPU
    // Release the window from the device before either goes.
    if (gpuDevice != NULL) {
        SDL_ReleaseWindowFromGPUDevice(gpuDevice, window);
        SDL_DestroyGPUDevice(gpuDevice);
    }
#endif
    if (window) {
        SDL_DestroyWindow(window);
    }

    if (glContext) {
        SDL_GL_DestroyContext(glContext);
    }

    if (keyMappings_normal)
        [keyMappings_normal release];

    if (keyMappings_shifted)
        [keyMappings_shifted release];

    SDL_Quit();

    if (matrixManager) {
        [matrixManager release];
    }

    [super dealloc];
}

- (NSRect)bounds
{
    return bounds;
}

- (NSSize)viewSize
{
    return viewSize;
}

- (NSSize)backingViewSize
{
    return bounds.size;
}

- (GLfloat)display_z
{
    return display_z;
}

- (GLfloat)x_offset
{
    return x_offset;
}

- (GLfloat)y_offset
{
    return y_offset;
}

- (GameController*)gameController
{
    return gameController;
}

- (void)setGameController:(GameController*)controller
{
    gameController = controller;
}

- (BOOL)inFullScreenMode
{
    return fullScreen;
}

#if OOLITE_SDL
- (void)setFullScreenMode:(BOOL)fsm
{
    fullScreen = fsm;

    // Save the settings for later.
    [[NSUserDefaults standardUserDefaults]
        setBool:fullScreen
         forKey:@"fullscreen"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)toggleScreenMode
{
    [self setFullScreenMode:!fullScreen];
    if (fullScreen) {
        [self initialiseGLWithSize:[self modeAsSize:currentSize]];
    } else {
        [self initialiseGLWithSize:currentWindowSize];
#if OOLITE_LINUX
        SDL_HideWindow(window);
        SDL_SetWindowPosition(window, SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED);
        SDL_ShowWindow(window);
#endif
    }
}

- (void)setDisplayMode:(int)mode fullScreen:(BOOL)fsm
{
    [self setFullScreenMode:fsm];
    currentSize = mode;
    if (fullScreen)
        [self initialiseGLWithSize:[self modeAsSize:mode]];
}

- (void)setScreenSize:(int)sizeIndex
{
    currentSize = sizeIndex;
    if (fullScreen)
        [self initialiseGLWithSize:[self modeAsSize:currentSize]];
}

- (NSMutableArray*)getScreenSizeArray
{
    return screenSizes;
}

- (NSSize)modeAsSize:(int)sizeIndex
{
    NSDictionary* mode = [screenSizes objectAtIndex:sizeIndex];
    return NSMakeSize([[mode objectForKey:kOODisplayWidth] intValue],
        [[mode objectForKey:kOODisplayHeight] intValue]);
}

#endif

- (void)updateScreen
{
    if (UNIVERSE) {
        [UNIVERSE drawUniverse]; // do all the drawing!
    } else {
        OORendererSetClearColor(0.0, 0.0, 0.0, 0.0); // not set up yet, draw a black screen
        OORendererBeginPass(&(OORenderPassDescriptor) { .target = kOORenderTargetCurrent, .colorLoad = kOOLoadClear, .depthLoad = kOOLoadKeep });
        OORendererEndPass();
    }

    [self presentFrame];
}

- (void)initSplashScreen
{
    if (!showSplashScreen)
        return;

    // too early for OOTexture!
    SDL_Surface* image = NULL;
    SDL_Rect dest;

    NSString* imagesDir = [[ResourceManager builtInPath] stringByAppendingPathComponent:@"Images"];

    image = SDL_LoadBMP([[imagesDir stringByAppendingPathComponent:@"splash.bmp"] UTF8String]);

    if (image == NULL) {
        SDL_DestroySurface(image);
        OOLogWARN(@"sdl.gameStart", @"%@", @"image 'splash.bmp' not found!");
        [self endSplashScreen];
        return;
    }

    dest.x = 0;
    dest.y = 0;
    dest.w = image->w;
    dest.h = image->h;

    [self createWindowWithSize:NSMakeSize(image->w, image->h)];
    OOSetOpenGLState(OPENGL_STATE_OVERLAY);
    float pixelDensity = SDL_GetWindowPixelDensity(window);
    if (pixelDensity == 0.0f) {
        pixelDensity = 1.0f;
    }

    OOGLViewport(0, 0, dest.w * pixelDensity, dest.h * pixelDensity);

    // The splash as RGBA bytes, whatever the BMP's layout.
    SDL_Surface* rgba = SDL_ConvertSurface(image, SDL_PIXELFORMAT_RGBA32);
    SDL_DestroySurface(image);
    if (rgba == NULL) {
        OOLog(@"Sdl.GameStart", @"%@", @"----- Encoding error within image 'splash.bmp'");
        [self endSplashScreen];
        return;
    }

    OOGLEnable(GL_TEXTURE_2D);
    OORendererSetClearColor(0.0f, 0.0f, 0.0f, 0.0f);
    OORendererBeginPass(&(OORenderPassDescriptor) { .target = kOORenderTargetCurrent, .colorLoad = kOOLoadClear, .depthLoad = kOOLoadKeep });

    [matrixManager resetProjection];
    [matrixManager orthoLeft:0.0f right:1.0f bottom:1.0f top:0.0f near:-1.0f far:1.0f];
    [matrixManager syncProjection];

    [matrixManager resetModelView];
    [matrixManager syncModelView];

    OOTextureDescriptor descriptor = {
        .width = (unsigned)rgba->w,
        .height = (unsigned)rgba->h,
        .levels = 1,
        .format = kOOTexelRGBA8,
        .repeatS = true, // GL's default wrap, as before
        .repeatT = true,
        .minFilter = kOOFilterLinear,
        .magFilter = kOOFilterLinear,
    };
    uint32_t texture = OORendererCreateTexture(&descriptor);
    size_t rowBytes = descriptor.width * 4;
    if ((size_t)rgba->pitch == rowBytes) {
        OORendererUploadTexture(texture, 0, 0, descriptor.width, descriptor.height, rgba->pixels);
    } else {
        // Uploads take tightly packed rows.
        uint8_t* packed = malloc(rowBytes * descriptor.height);
        if (packed != NULL) {
            for (unsigned row = 0; row < descriptor.height; row++)
                memcpy(packed + row * rowBytes, (const uint8_t*)rgba->pixels + row * rgba->pitch, rowBytes);
            OORendererUploadTexture(texture, 0, 0, descriptor.width, descriptor.height, packed);
            free(packed);
        }
    }
    SDL_DestroySurface(rgba);

    OOGLBindTexture(GL_TEXTURE_2D, texture);
    OOImmediateBegin(kOOPrimitiveQuads);

    OOImmediateTexCoord2f(0, 0);
    OOImmediateVertex2f(0, 0);
    OOImmediateTexCoord2f(1, 0);
    OOImmediateVertex2f(1, 0);
    OOImmediateTexCoord2f(1, 1);
    OOImmediateVertex2f(1, 1);
    OOImmediateTexCoord2f(0, 1);
    OOImmediateVertex2f(0, 1);

    OOImmediateEnd();
    OORendererEndPass();
    OORendererFinish();

    [self presentFrame];
    [matrixManager resetModelView];
    [matrixManager syncModelView];

    OOGLBindTexture(GL_TEXTURE_2D, 0);
    OORendererDeleteTexture(texture);

    OOGLDisable(GL_TEXTURE_2D);
    OOVerifyOpenGLState();
}

- (void)getDisplayDimensions:(unsigned*)width height:(unsigned*)height
{
    SDL_DisplayID displayID = SDL_GetDisplayForWindow(window);

    SDL_Rect displaybounds;
    if (SDL_GetDisplayBounds(displayID, &displaybounds)) {
        if (width)
            *width = (unsigned)displaybounds.w;
        if (height)
            *height = (unsigned)displaybounds.h;
    }
}

- (BOOL)isRunningOnPrimaryDisplayDevice
{
    if (!window) {
        return NO;
    }

    SDL_DisplayID windowDisplayID = SDL_GetDisplayForWindow(window);
    SDL_DisplayID primaryDisplayID = SDL_GetPrimaryDisplay();

    return (windowDisplayID != 0 && windowDisplayID == primaryDisplayID);
}

- (void)grabMouseInsideGameWindow:(BOOL)value
{
    SDL_SetWindowMouseGrab(window, value);
    grabMouseStatus = value;
}

- (void)stringToClipboard:(NSString*)stringToCopy
{
    if (stringToCopy) {
        const char* clipboardText = [stringToCopy UTF8String];
        if (!SDL_SetClipboardText(clipboardText)) {
            OOLog(@"stringToClipboard.failed", @"Failed to copy string %@ to clipboard: %s", stringToCopy, SDL_GetError());
        }
    }
}

#if OOLITE_WINDOWS

- (BOOL)atDesktopResolution
{
    return atDesktopResolution;
}
#endif

#if OOLITE_HDR

- (BOOL)hdrOutput
{
    return _hdrOutput;
}

- (BOOL)isOutputDisplayHDREnabled
{
    BOOL result = NO;
    SDL_DisplayID displayID = SDL_GetPrimaryDisplay(); // Get the primary display ID
    if (displayID == 0) {
        OOLog(@"gameView.isOutputDisplayHDREnabled", @"Error! Failed to retrieve primary display ID: %s", SDL_GetError());
        return NO;
    }
    SDL_PropertiesID props = SDL_GetDisplayProperties(displayID); // Retrieve properties for the target display
    if (props == 0) {
        OOLog(@"gameView.isOutputDisplayHDREnabled", @"Error! Failed to get display properties: %s", SDL_GetError());
        return NO;
    }
    result = SDL_GetBooleanProperty(props, SDL_PROP_DISPLAY_HDR_ENABLED_BOOLEAN, false); // Query for HDR enabling
    OOLog(@"gameView.isOutputDisplayHDREnabled", @"HDR display output requested - checking availability: %@", result ? @"YES" : @"NO");
    return result;
}

- (float)hdrOutputScale
{
#if OOLITE_MAC_OS_X && OO_RENDERER_SDL_GPU
    /*  The HDR final shader writes scRGB, where 1.0 is 80 nits. macOS's EDR
        instead puts SDR white at 1.0, so paper white goes there.
    */
    return 80.0f / _hdrPaperWhiteBrightness;
#else
    return 1.0f;
#endif
}

- (float)hdrToneMappingMaxBrightness
{
#if OOLITE_MAC_OS_X && OO_RENDERER_SDL_GPU
    /*  EDR can show up to headroom x SDR white, and the headroom follows the
        display's brightness setting, so aim the tone mappers no higher.
    */
    float headroom = SDL_GetFloatProperty(SDL_GetWindowProperties(window), SDL_PROP_WINDOW_HDR_HEADROOM_FLOAT, 0.0f);
    if (headroom > 1.0f)
        return fminf(_hdrMaxBrightness, _hdrPaperWhiteBrightness * headroom);
#endif
    return _hdrMaxBrightness;
}

- (float)hdrMaxBrightness
{
    return _hdrMaxBrightness;
}

- (void)setHDRMaxBrightness:(float)newMaxBrightness
{
    if (newMaxBrightness < MIN_HDR_MAXBRIGHTNESS)
        newMaxBrightness = MIN_HDR_MAXBRIGHTNESS;
    if (newMaxBrightness > MAX_HDR_MAXBRIGHTNESS)
        newMaxBrightness = MAX_HDR_MAXBRIGHTNESS;
    _hdrMaxBrightness = newMaxBrightness;

    [[NSUserDefaults standardUserDefaults] setFloat:_hdrMaxBrightness forKey:@"hdr-max-brightness"];
}

- (float)hdrPaperWhiteBrightness
{
    return _hdrPaperWhiteBrightness;
}

- (void)setHDRPaperWhiteBrightness:(float)newPaperWhiteBrightness
{
    if (newPaperWhiteBrightness < MIN_HDR_PAPERWHITE)
        newPaperWhiteBrightness = MIN_HDR_PAPERWHITE;
    if (newPaperWhiteBrightness > MAX_HDR_PAPERWHITE)
        newPaperWhiteBrightness = MAX_HDR_PAPERWHITE;
    _hdrPaperWhiteBrightness = newPaperWhiteBrightness;

    [[NSUserDefaults standardUserDefaults] setFloat:_hdrPaperWhiteBrightness forKey:@"hdr-paperwhite-brightness"];
}

- (OOHDRToneMapper)hdrToneMapper
{
    return _hdrToneMapper;
}

- (void)setHDRToneMapper:(OOHDRToneMapper)newToneMapper
{
    if (newToneMapper > OOHDR_TONEMAPPER_REINHARD)
        newToneMapper = OOHDR_TONEMAPPER_REINHARD;
    if (newToneMapper < OOHDR_TONEMAPPER_NONE)
        newToneMapper = OOHDR_TONEMAPPER_NONE;
    _hdrToneMapper = newToneMapper;
}

#else // no HDR output

- (BOOL)hdrOutput
{
    return NO;
}

- (BOOL)isOutputDisplayHDREnabled
{
    return NO;
}

#endif // OOLITE_HDR

- (OOSDRToneMapper)sdrToneMapper
{
    return _sdrToneMapper;
}

- (void)setSDRToneMapper:(OOSDRToneMapper)newToneMapper
{
    if (newToneMapper > OOSDR_TONEMAPPER_REINHARD)
        newToneMapper = OOSDR_TONEMAPPER_REINHARD;
    if (newToneMapper < OOSDR_TONEMAPPER_NONE)
        newToneMapper = OOSDR_TONEMAPPER_NONE;
    _sdrToneMapper = newToneMapper;
}

- (float)colorSaturation
{
    return _colorSaturation;
}

- (void)adjustColorSaturation:(float)colorSaturationAdjustment;
{
    _colorSaturation += colorSaturationAdjustment;
    _colorSaturation = OOClamp_0_max_f(_colorSaturation, MAX_COLOR_SATURATION);
}

- (BOOL)snapShot:(NSString*)filename
{
    BOOL snapShotOK = YES;
    SDL_Surface* tmpSurface;

    // backup the previous directory
    NSString* originalDirectory = [[NSFileManager defaultManager] currentDirectoryPath];
    // use the snapshots directory
    [[NSFileManager defaultManager] chdirToSnapshotPath];

    BOOL withFilename = (filename != nil);
    static unsigned imageNo = 0;
    unsigned tmpImageNo = 0;
    NSString* pathToPic = nil;
    NSString* baseName = @"oolite";

#if SNAPSHOTS_PNG_FORMAT
    NSString* extension = @".png";
#else
    NSString* extension = @".bmp";
#endif

    if (withFilename) {
        baseName = filename;
        pathToPic = [filename stringByAppendingString:extension];
    } else {
        tmpImageNo = imageNo;
    }

    if (withFilename && [[NSFileManager defaultManager] fileExistsAtPath:pathToPic]) {
        OOLog(@"screenshot.filenameExists", @"Snapshot \"%@%@\" already exists - adding numerical sequence.", pathToPic, extension);
        pathToPic = nil;
    }

    if (pathToPic == nil) {
        do {
            tmpImageNo++;
            pathToPic = [NSString stringWithFormat:@"%@-%03d%@", baseName, tmpImageNo, extension];
        } while ([[NSFileManager defaultManager] fileExistsAtPath:pathToPic]);
    }

    if (!withFilename) {
        imageNo = tmpImageNo;
    }

#if OOLITE_MAC_OS_X || OO_RENDERER_SDL_GPU
    /*  No window surface on macOS (see createWindowWithSize:), nor where the
        window belongs to the SDL_GPU device; describe the drawable instead.
    */
    SDL_Surface* surface = NULL;
    {
        int pixelWidth, pixelHeight;
        SDL_GetWindowSizeInPixels(window, &pixelWidth, &pixelHeight);
        surface = SDL_CreateSurface(pixelWidth, pixelHeight, SDL_PIXELFORMAT_ARGB8888);
    }
#else
    SDL_Surface* surface = SDL_GetWindowSurface(window);
#endif
    OOLog(@"screenshot", @"Saving screen shot \"%@\" (%u x %u pixels).", pathToPic, surface->w, surface->h);

    int pitch = surface->pitch;
    unsigned char* pixls = malloc(pitch * surface->h);
    int y;
    int off;
    // In HDR, three floats per pixel, rows packed, as SaveEXRSnapshot and stbi_write_hdr read them.
    GLfloat* pixlsf = NULL;

#if OOLITE_HDR
    if ([self hdrOutput]) {
        /*  The frame is linear and runs past 1.0, so reading it as bytes
            would clip it and leave it unencoded. Read the floats once; the
            PNG is made from them and the HDR snapshot below saves them.
        */
        pixlsf = (GLfloat*)malloc((size_t)surface->w * surface->h * 3 * sizeof(GLfloat));
        for (y = surface->h - 1, off = 0; y >= 0; y--, off += surface->w * 3) {
            OORendererReadPixels(0, y, surface->w, 1, kOOPixelsRGBFloat, pixlsf + off);
        }
        float scale = 80.0f / (_hdrPaperWhiteBrightness * [self hdrOutputScale]);
        for (y = 0; y < surface->h; y++) {
            const GLfloat* in = pixlsf + (size_t)y * surface->w * 3;
            unsigned char* out = pixls + (size_t)y * pitch;
            for (int x = 0; x < surface->w; x++) {
                out[x * 4 + 0] = SDRByteFromHDR(in[x * 3 + 2], scale);
                out[x * 4 + 1] = SDRByteFromHDR(in[x * 3 + 1], scale);
                out[x * 4 + 2] = SDRByteFromHDR(in[x * 3 + 0], scale);
                out[x * 4 + 3] = 255;
            }
        }
    } else
#endif
    {
        for (y = surface->h - 1, off = 0; y >= 0; y--, off += pitch) {
            OORendererReadPixels(0, y, surface->w, 1, kOOPixelsBGRA8, pixls + off);
        }
    }

    tmpSurface = SDL_CreateSurfaceFrom(surface->w, surface->h, surface->format, pixls, surface->pitch);
#if SNAPSHOTS_PNG_FORMAT
    if (!SDL_SavePNG(tmpSurface, [pathToPic UTF8String])) {
        OOLog(@"screenshotPNG", @"Failed to save %@", pathToPic);
        snapShotOK = NO;
    }
#else
    if (!SDL_SaveBMP(tmpSurface, [pathToPic UTF8String])) {
        OOLog(@"screenshotBMP", @"Failed to save %@", pathToPic);
        snapShotOK = NO;
    }
#endif
    SDL_DestroySurface(tmpSurface);
    free(pixls);

    // if outputting HDR signal, save also either an .exr or a Radiance .hdr snapshot
    if (pixlsf != NULL) {
        NSString* fileExtension = [[NSUserDefaults standardUserDefaults] oo_stringForKey:@"hdr-snapshot-format" defaultValue:SNAPSHOTHDR_EXTENSION_DEFAULT];

        // we accept file extension with or without a leading dot; if it is without, insert it at the beginning now
        if (![[fileExtension substringToIndex:1] isEqual:@"."])
            fileExtension = [@"." stringByAppendingString:fileExtension];

        if (![fileExtension isEqual:SNAPSHOTHDR_EXTENSION_EXR] && ![fileExtension isEqual:SNAPSHOTHDR_EXTENSION_HDR]) {
            OOLog(@"screenshotHDR", @"Unrecognized HDR file format requested, defaulting to %@", SNAPSHOTHDR_EXTENSION_DEFAULT);
            fileExtension = SNAPSHOTHDR_EXTENSION_DEFAULT;
        }

        NSString* pathToPicHDR = [pathToPic stringByReplacingOccurrencesOfString:@".png" withString:fileExtension];
        OOLog(@"screenshot", @"Saving screen shot \"%@\" (%u x %u pixels).", pathToPicHDR, surface->w, surface->h);

        if (([fileExtension isEqual:SNAPSHOTHDR_EXTENSION_EXR] && SaveEXRSnapshot([pathToPicHDR cStringUsingEncoding:NSUTF8StringEncoding], surface->w, surface->h, pixlsf) != 0) // TINYEXR_SUCCESS
            || ([fileExtension isEqual:SNAPSHOTHDR_EXTENSION_HDR] && !stbi_write_hdr([pathToPicHDR cStringUsingEncoding:NSUTF8StringEncoding], surface->w, surface->h, 3, pixlsf))) {
            OOLog(@"screenshotHDR", @"Failed to save %@", pathToPicHDR);
            snapShotOK = NO;
        }

        free(pixlsf);
    }

#if OOLITE_MAC_OS_X || OO_RENDERER_SDL_GPU
    SDL_DestroySurface(surface);
#endif

    // return to the previous directory
    [[NSFileManager defaultManager] changeCurrentDirectoryPath:originalDirectory];
    return snapShotOK;
}

// Full screen mode enumerator.
- (void)populateFullScreenModelist
{
    int i;
    SDL_DisplayMode** modes;
    NSMutableDictionary* mode;
    SDL_DisplayID displayId = [self getDisplayId];

    screenSizes = [[NSMutableArray alloc] init];

    // The default resolution (slot 0) is the resolution we are
    // already in since this is guaranteed to work.
    mode = [self getNativeSize];
    [screenSizes addObject:mode];

    int displayModeCount;
    modes = SDL_GetFullscreenDisplayModes(displayId, &displayModeCount);
    if (!displayModeCount) {
        OOLog(@"display.mode.list.none", @"%@", @"SDL didn't return any screen modes");
        return;
    }

    for (i = 0; i < displayModeCount; i++) {
        mode = [NSMutableDictionary dictionary];
        [mode setValue:[NSNumber numberWithInt:(int)modes[i]->w]
                forKey:kOODisplayWidth];
        [mode setValue:[NSNumber numberWithInt:(int)modes[i]->h]
                forKey:kOODisplayHeight];
        [mode setValue:[NSNumber numberWithFloat:(int)modes[i]->refresh_rate]
                forKey:kOODisplayRefreshRate];
        if (![screenSizes containsObject:mode]) {
            [screenSizes addObject:mode];
            OOLog(@"display.mode.list", @"Added res %d x %d", modes[i]->w, modes[i]->h);
        }
    }
    SDL_free(modes);
}

// Save and restore window sizes to/from defaults.
- (void)saveWindowSize:(NSSize)windowSize
{
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    [defaults setInteger:(int)windowSize.width forKey:@"window_width"];
    [defaults setInteger:(int)windowSize.height forKey:@"window_height"];
    currentWindowSize = windowSize;
}

- (NSSize)loadWindowSize
{
    NSSize windowSize;
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:@"window_width"] && [defaults objectForKey:@"window_height"]) {
        windowSize = NSMakeSize([defaults integerForKey:@"window_width"],
            [defaults integerForKey:@"window_height"]);
    } else {
        windowSize = NSMakeSize(WINDOW_SIZE_DEFAULT_WIDTH, WINDOW_SIZE_DEFAULT_HEIGHT);
    }
    currentWindowSize = windowSize;
    return windowSize;
}

- (int)loadFullscreenSettings
{
    currentSize = 0;
    int width = 0, height = 0, refresh = 0;
    unsigned i;

    NSArray* cmdline_arguments = [[NSProcessInfo processInfo] arguments];

    NSUserDefaults* userDefaults = [NSUserDefaults standardUserDefaults];
    if ([userDefaults objectForKey:@"display_width"])
        width = [userDefaults integerForKey:@"display_width"];
    if ([userDefaults objectForKey:@"display_height"])
        height = [userDefaults integerForKey:@"display_height"];
    if ([userDefaults objectForKey:@"display_refresh"])
        refresh = [userDefaults integerForKey:@"display_refresh"];
    if ([userDefaults objectForKey:@"fullscreen"])
        fullScreen = [userDefaults boolForKey:@"fullscreen"];

    // Check if -fullscreen or -windowed has been passed on the command line. If yes,
    // set it regardless of what is set by .GNUstepDefaults. If both are found in the
    // arguments list, the one that comes last wins.
    for (i = 0; i < [cmdline_arguments count]; i++) {
        if ([[cmdline_arguments objectAtIndex:i] isEqual:@"-fullscreen"])
            fullScreen = YES;
        if ([[cmdline_arguments objectAtIndex:i] isEqual:@"-windowed"])
            fullScreen = NO;
    }

    if (width && height) {
        currentSize = [self findDisplayModeForWidth:width Height:height Refresh:refresh];
        return currentSize;
    }
    return currentSize;
}

- (int)findDisplayModeForWidth:(unsigned int)d_width Height:(unsigned int)d_height Refresh:(unsigned int)d_refresh
{
    int i, modeCount;
    NSDictionary* mode;
    unsigned int modeWidth, modeHeight, modeRefresh;

    modeCount = [screenSizes count];

    for (i = 0; i < modeCount; i++) {
        mode = [screenSizes objectAtIndex:i];
        modeWidth = [[mode objectForKey:kOODisplayWidth] intValue];
        modeHeight = [[mode objectForKey:kOODisplayHeight] intValue];
        modeRefresh = [[mode objectForKey:kOODisplayRefreshRate] intValue];
        if ((modeWidth == d_width) && (modeHeight == d_height) && (modeRefresh == d_refresh)) {
            OOLog(@"display.mode.found", @"Found mode %@", mode);
            return i;
        }
    }

    OOLog(@"display.mode.found.failed", @"Failed to find mode: width=%d height=%d refresh=%d", d_width, d_height, d_refresh);
    OOLog(@"display.mode.found.failed.list", @"Contents of list: %@", screenSizes);
    return 0;
}

- (NSSize)currentScreenSize
{
    NSDictionary* mode = [screenSizes objectAtIndex:currentSize];

    if (mode) {
        return NSMakeSize([[mode objectForKey:kOODisplayWidth] intValue],
            [[mode objectForKey:kOODisplayHeight] intValue]);
    }
    OOLog(@"display.mode.unknown", @"%@", @"Screen size unknown!");
    return NSMakeSize(WINDOW_SIZE_DEFAULT_WIDTH, WINDOW_SIZE_DEFAULT_HEIGHT);
}

- (NSDictionary*)currentScreenMode
{
    NSDictionary* mode = [screenSizes objectAtIndex:currentSize];
    return [[mode retain] autorelease];
}

- (void)setFov:(float)value fromFraction:(BOOL)fromFraction
{
    _fov = fromFraction ? value : tan((value / 2) * M_PI / 180);
}

- (float)fov:(BOOL)inFraction
{
    return inFraction ? _fov : 2 * atan(_fov) * 180 / M_PI;
}

- (BOOL)msaa
{
    return _msaa;
}

- (void)setMsaa:(BOOL)newMsaa
{
    _msaa = !!newMsaa;
}

- (OOOpenGLMatrixManager*)getOpenGLMatrixManager
{
    return matrixManager;
}

+ (BOOL)pollShiftKey
{
#if !OOLITE_WINDOWS
    return 0 != (SDL_GetModState() & (SDL_KMOD_LSHIFT | SDL_KMOD_RSHIFT));
#else
    // SDL_GetModState() does not seem to do exactly what is intended under Windows. For this reason,
    // the GetKeyState Windows API call is used to detect the Shift keypress. -- Nikos.
    return 0 != (GetKeyState(VK_SHIFT) & 0x100);
#endif
}

#ifndef NDEBUG
- (void)dumpRGBAToFileNamed:(NSString*)name
                      bytes:(uint8_t*)bytes
                      width:(NSUInteger)width
                     height:(NSUInteger)height
                   rowBytes:(NSUInteger)rowBytes
{
    if (name == nil || bytes == NULL || width == 0 || height == 0 || rowBytes < width * 4)
        return;

    // use the snapshots directory
    NSString* dumpFile = [[NSHomeDirectory() stringByAppendingPathComponent:@SAVEDIR] stringByAppendingPathComponent:@SNAPSHOTDIR];
    dumpFile = [dumpFile stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.png", name]];

    SDL_Surface* tmpSurface = SDL_CreateSurfaceFrom(width, height, SDL_PIXELFORMAT_RGBA32, bytes, rowBytes);
    SDL_SavePNG(tmpSurface, [dumpFile UTF8String]);
    SDL_DestroySurface(tmpSurface);
}

- (void)dumpRGBToFileNamed:(NSString*)name
                     bytes:(uint8_t*)bytes
                     width:(NSUInteger)width
                    height:(NSUInteger)height
                  rowBytes:(NSUInteger)rowBytes
{
    if (name == nil || bytes == NULL || width == 0 || height == 0 || rowBytes < width * 3)
        return;

    // use the snapshots directory
    NSString* dumpFile = [[NSHomeDirectory() stringByAppendingPathComponent:@SAVEDIR] stringByAppendingPathComponent:@SNAPSHOTDIR];
    dumpFile = [dumpFile stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.png", name]];

    SDL_Surface* tmpSurface = SDL_CreateSurfaceFrom(width, height, SDL_PIXELFORMAT_RGB24, bytes, rowBytes);
    SDL_SavePNG(tmpSurface, [dumpFile UTF8String]);
    SDL_DestroySurface(tmpSurface);
}

- (void)dumpGrayToFileNamed:(NSString*)name
                      bytes:(uint8_t*)bytes
                      width:(NSUInteger)width
                     height:(NSUInteger)height
                   rowBytes:(NSUInteger)rowBytes
{
    if (name == nil || bytes == NULL || width == 0 || height == 0 || rowBytes < width)
        return;

    // use the snapshots directory
    NSString* dumpFile = [[NSHomeDirectory() stringByAppendingPathComponent:@SAVEDIR] stringByAppendingPathComponent:@SNAPSHOTDIR];
    dumpFile = [dumpFile stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.png", name]];

    SDL_Surface* tmpSurface = SDL_CreateSurface(width, height, SDL_PIXELFORMAT_RGBA32);
    for (int y = 0; y < height; y++) {
        uint8_t* srcRow = bytes + rowBytes * y;
        uint8_t* dstRow = (uint8_t*)tmpSurface->pixels + y * tmpSurface->pitch;
        for (int x = 0; x < width; x++) {
            dstRow[4 * x + 0] = srcRow[x];
            dstRow[4 * x + 1] = srcRow[x];
            dstRow[4 * x + 2] = srcRow[x];
            dstRow[4 * x + 3] = '\xff';
        }
    }
    SDL_SavePNG(tmpSurface, [dumpFile UTF8String]);
    SDL_DestroySurface(tmpSurface);
}

- (void)dumpGrayAlphaToFileNamed:(NSString*)name
                           bytes:(uint8_t*)bytes
                           width:(NSUInteger)width
                          height:(NSUInteger)height
                        rowBytes:(NSUInteger)rowBytes
{
    if (name == nil || bytes == NULL || width == 0 || height == 0 || rowBytes < width * 2)
        return;

    // use the snapshots directory
    NSString* dumpFile = [[NSHomeDirectory() stringByAppendingPathComponent:@SAVEDIR] stringByAppendingPathComponent:@SNAPSHOTDIR];
    dumpFile = [dumpFile stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.png", name]];

    SDL_Surface* tmpSurface = SDL_CreateSurfaceFrom(width, height, SDL_PIXELFORMAT_RGBA32, bytes, rowBytes);
    for (int y = 0; y < height; y++) {
        uint8_t* srcRow = bytes + rowBytes * y;
        uint8_t* dstRow = (uint8_t*)tmpSurface->pixels + y * tmpSurface->pitch;
        for (int x = 0; x < width; x++) {
            dstRow[4 * x + 0] = srcRow[2 * x];
            dstRow[4 * x + 1] = srcRow[2 * x];
            dstRow[4 * x + 2] = srcRow[2 * x];
            dstRow[4 * x + 3] = srcRow[2 * x + 1];
        }
    }
    SDL_SavePNG(tmpSurface, [dumpFile UTF8String]);
    SDL_DestroySurface(tmpSurface);
}

- (void)dumpRGBAToRGBFileNamed:(NSString*)rgbName
              andGrayFileNamed:(NSString*)grayName
                         bytes:(uint8_t*)bytes
                         width:(NSUInteger)width
                        height:(NSUInteger)height
                      rowBytes:(NSUInteger)rowBytes
{
    if ((rgbName == nil && grayName == nil) || bytes == NULL || width == 0 || height == 0 || rowBytes < width * 4)
        return;

    uint8_t *rgbBytes, *rgbPx, *grayBytes, *grayPx, *srcPx;
    NSUInteger x, y;
    BOOL trivalAlpha = YES;

    rgbPx = rgbBytes = malloc(width * height * 3);
    if (rgbBytes == NULL)
        return;

    grayPx = grayBytes = malloc(width * height);
    if (grayBytes == NULL) {
        free(rgbBytes);
        return;
    }

    for (y = 0; y < height; y++) {
        srcPx = bytes + rowBytes * y;

        for (x = 0; x < width; x++) {
            *rgbPx++ = *srcPx++;
            *rgbPx++ = *srcPx++;
            *rgbPx++ = *srcPx++;
            trivalAlpha = trivalAlpha && ((*srcPx == 0xFF) || (*srcPx == 0x00)); // Look for any "interesting" pixels in alpha.
            *grayPx++ = *srcPx++;
        }
    }

    [self dumpRGBToFileNamed:rgbName
                       bytes:rgbBytes
                       width:width
                      height:height
                    rowBytes:width * 3];
    free(rgbBytes);

    if (!trivalAlpha) {
        [self dumpGrayToFileNamed:grayName
                            bytes:grayBytes
                            width:width
                           height:height
                         rowBytes:width];
    }
    free(grayBytes);
}
#endif

#ifndef NDEBUG
- (BOOL)simulateKeyNamed:(NSString*)name down:(BOOL)down
{
    SDL_Scancode scancode = SDL_GetScancodeFromName([name UTF8String]);
    if (scancode == SDL_SCANCODE_UNKNOWN)
        return NO;
    SDL_Event event = { 0 };
    event.type = down ? SDL_EVENT_KEY_DOWN : SDL_EVENT_KEY_UP;
    event.key.timestamp = SDL_GetTicksNS();
    event.key.scancode = scancode;
    event.key.key = SDL_GetKeyFromScancode(scancode, SDL_KMOD_NONE, false);
    event.key.down = down;
    SDL_PushEvent(&event);
    return YES;
}
#endif

@end
