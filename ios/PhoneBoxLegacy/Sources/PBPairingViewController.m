#import "PBPairingViewController.h"
#import "PBTheme.h"
#import "PBAgentClient.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>

@interface PBPairingViewController () <AVCaptureMetadataOutputObjectsDelegate, UITextFieldDelegate>
@property (nonatomic, strong) PBTheme *theme;
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *scanButton;
@property (nonatomic, strong) UIButton *usbManualButton;
@property (nonatomic, strong) UITextField *linkField;
@property (nonatomic, strong) UIButton *pasteButton;
@property (nonatomic, strong) UIButton *pairLinkButton;
@property (nonatomic, strong) UIButton *cancelButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;

// QR Scanner overlay
@property (nonatomic, strong) UIView *scannerContainer;
@property (nonatomic, strong) AVCaptureSession *captureSession;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, strong) UIButton *closeScannerButton;
@property (nonatomic, strong) UILabel *scannerHintLabel;
@property (nonatomic, assign) BOOL handlingScan;

@property (nonatomic, strong) PBPairLink *pendingDeepLink;
@property (nonatomic, strong) PBPairedComputer *pendingOfflineComputer;
@end

@implementation PBPairingViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.theme = [PBTheme themeWithName:@"default" accentHex:nil];
    self.view.backgroundColor = self.theme.backgroundColor;

    _cardView = [[UIView alloc] initWithFrame:CGRectZero];
    _cardView.backgroundColor = self.theme.cardColor;
    _cardView.layer.cornerRadius = 16.0f;
    _cardView.layer.borderWidth = 1.0f;
    _cardView.layer.borderColor = self.theme.borderColor.CGColor;
    [self.view addSubview:_cardView];

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.text = @"PhoneBox Legacy (iPad / iOS 8)";
    _titleLabel.font = [PBTheme boldFontOfSize:24.0f];
    _titleLabel.textColor = self.theme.textColor;
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    [_cardView addSubview:_titleLabel];

    _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _subtitleLabel.text = @"Scanne den QR-Code (WLAN oder Offline-USB), füge einen Link/JSON ein oder kopple direkt ohne WLAN per USB-Kabel.";
    _subtitleLabel.font = [PBTheme regularFontOfSize:13.5f];
    _subtitleLabel.textColor = self.theme.mutedColor;
    _subtitleLabel.textAlignment = NSTextAlignmentCenter;
    _subtitleLabel.numberOfLines = 0;
    [_cardView addSubview:_subtitleLabel];

    _scanButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_scanButton setTitle:@"QR-Code mit Kamera scannen" forState:UIControlStateNormal];
    [_scanButton setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    _scanButton.titleLabel.font = [PBTheme boldFontOfSize:15.5f];
    _scanButton.backgroundColor = self.theme.cpuColor;
    _scanButton.layer.cornerRadius = 10.0f;
    [_scanButton addTarget:self action:@selector(onStartScanner) forControlEvents:UIControlEventTouchUpInside];
    [_cardView addSubview:_scanButton];

    _usbManualButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_usbManualButton setTitle:@"Ohne WLAN (per USB) manuell koppeln" forState:UIControlStateNormal];
    [_usbManualButton setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    _usbManualButton.titleLabel.font = [PBTheme boldFontOfSize:15.0f];
    _usbManualButton.backgroundColor = self.theme.petrolColor;
    _usbManualButton.layer.cornerRadius = 10.0f;
    _usbManualButton.layer.borderWidth = 1.0f;
    _usbManualButton.layer.borderColor = [self.theme.infoColor colorWithAlphaComponent:0.55f].CGColor;
    [_usbManualButton addTarget:self action:@selector(onManualUSBPairing) forControlEvents:UIControlEventTouchUpInside];
    [_cardView addSubview:_usbManualButton];

    _linkField = [[UITextField alloc] initWithFrame:CGRectZero];
    _linkField.backgroundColor = [UIColor colorWithWhite:1.0f alpha:0.06f];
    _linkField.textColor = self.theme.textColor;
    _linkField.font = [PBTheme monoFontOfSize:12.0f];
    _linkField.layer.cornerRadius = 8.0f;
    _linkField.layer.borderWidth = 1.0f;
    _linkField.layer.borderColor = self.theme.borderColor.CGColor;
    _linkField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _linkField.autocorrectionType = UITextAutocorrectionTypeNo;
    _linkField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _linkField.returnKeyType = UIReturnKeyGo;
    _linkField.delegate = self;
    _linkField.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"  phonebox-usb://... , phonebox://... oder JSON einfügen"
                                                                       attributes:@{ NSForegroundColorAttributeName: self.theme.dimColor }];
    [_cardView addSubview:_linkField];

    _pasteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_pasteButton setTitle:@"Einfügen" forState:UIControlStateNormal];
    [_pasteButton setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    _pasteButton.titleLabel.font = [PBTheme mediumFontOfSize:14.0f];
    _pasteButton.backgroundColor = self.theme.cardHighlightColor;
    _pasteButton.layer.cornerRadius = 8.0f;
    [_pasteButton addTarget:self action:@selector(onPasteLink) forControlEvents:UIControlEventTouchUpInside];
    [_cardView addSubview:_pasteButton];

    _pairLinkButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_pairLinkButton setTitle:@"Link verbinden" forState:UIControlStateNormal];
    [_pairLinkButton setTitleColor:self.theme.textColor forState:UIControlStateNormal];
    _pairLinkButton.titleLabel.font = [PBTheme boldFontOfSize:15.0f];
    _pairLinkButton.backgroundColor = [self.theme.infoColor colorWithAlphaComponent:0.35f];
    _pairLinkButton.layer.cornerRadius = 8.0f;
    [_pairLinkButton addTarget:self action:@selector(onSubmitLink) forControlEvents:UIControlEventTouchUpInside];
    [_cardView addSubview:_pairLinkButton];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _statusLabel.font = [PBTheme regularFontOfSize:13.0f];
    _statusLabel.textColor = self.theme.warnColor;
    _statusLabel.textAlignment = NSTextAlignmentCenter;
    _statusLabel.numberOfLines = 0;
    [_cardView addSubview:_statusLabel];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
    _spinner.hidesWhenStopped = YES;
    [_cardView addSubview:_spinner];

    if (self.allowsCancel) {
        _cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_cancelButton setTitle:@"Abbrechen" forState:UIControlStateNormal];
        [_cancelButton setTitleColor:self.theme.mutedColor forState:UIControlStateNormal];
        _cancelButton.titleLabel.font = [PBTheme mediumFontOfSize:15.0f];
        [_cancelButton addTarget:self action:@selector(onCancel) forControlEvents:UIControlEventTouchUpInside];
        [_cardView addSubview:_cancelButton];
    }

    if (self.pendingDeepLink) {
        PBPairLink *l = self.pendingDeepLink;
        self.pendingDeepLink = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self presentConfirmationForPairLink:l];
        });
    } else if (self.pendingOfflineComputer) {
        PBPairedComputer *pc = self.pendingOfflineComputer;
        self.pendingOfflineComputer = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self presentConfirmationForOfflineUSBComputer:pc];
        });
    }
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat cw = MIN(560.0f, w - 40.0f);
    CGFloat ch = self.allowsCancel ? 462.0f : 422.0f;
    self.cardView.frame = CGRectMake((w - cw) * 0.5f, MAX(20.0f, (h - ch) * 0.45f), cw, ch);

    CGFloat pad = 24.0f;
    CGFloat iw = cw - pad * 2.0f;
    CGFloat y = 22.0f;
    self.titleLabel.frame = CGRectMake(pad, y, iw, 30.0f); y += 36.0f;
    self.subtitleLabel.frame = CGRectMake(pad, y, iw, 48.0f); y += 56.0f;
    self.scanButton.frame = CGRectMake(pad, y, iw, 44.0f); y += 54.0f;
    self.usbManualButton.frame = CGRectMake(pad, y, iw, 44.0f); y += 56.0f;
    self.linkField.frame = CGRectMake(pad, y, iw, 40.0f); y += 48.0f;

    CGFloat bw = (iw - 10.0f) * 0.5f;
    self.pasteButton.frame = CGRectMake(pad, y, bw, 40.0f);
    self.pairLinkButton.frame = CGRectMake(pad + bw + 10.0f, y, bw, 40.0f);
    y += 50.0f;

    self.spinner.center = CGPointMake(cw * 0.5f, y + 10.0f);
    self.statusLabel.frame = CGRectMake(pad, y, iw, 54.0f);
    if (self.cancelButton) {
        self.cancelButton.frame = CGRectMake(pad, ch - 42.0f, iw, 34.0f);
    }

    if (self.scannerContainer) {
        self.scannerContainer.frame = self.view.bounds;
        self.previewLayer.frame = self.scannerContainer.bounds;
        self.closeScannerButton.frame = CGRectMake(20.0f, 20.0f, 110.0f, 40.0f);
        self.scannerHintLabel.frame = CGRectMake(20.0f, self.scannerContainer.bounds.size.height - 56.0f, self.scannerContainer.bounds.size.width - 40.0f, 36.0f);
        [self updateVideoOrientation];
    }
}

#pragma mark - Actions

- (void)onCancel {
    [self stopScanner];
    if ([self.delegate respondsToSelector:@selector(pairingViewControllerDidCancel:)]) {
        [self.delegate pairingViewControllerDidCancel:self];
    }
}

- (void)onPasteLink {
    NSString *pb = [UIPasteboard generalPasteboard].string;
    if (pb.length > 0) {
        self.linkField.text = pb;
        [self onSubmitLink];
    } else {
        self.statusLabel.text = @"Die Zwischenablage ist leer.";
    }
}

- (void)onSubmitLink {
    [self.linkField resignFirstResponder];
    NSString *raw = self.linkField.text ?: @"";

    // 1. Offline pure-USB URI (phonebox-usb://... / phonebox://usb?...) or JSON — ZERO Wi-Fi needed!
    NSString *usbErr = nil;
    PBPairedComputer *usbPC = [PBPairedComputer usbComputerFromImportString:raw errorMessage:&usbErr];
    if (usbPC) {
        [self presentConfirmationForOfflineUSBComputer:usbPC];
        return;
    }
    if (usbErr.length > 0) {
        self.statusLabel.textColor = self.theme.errColor;
        self.statusLabel.text = usbErr;
        return;
    }

    // 2. Standard Wi-Fi pairing link (phonebox://pair?... or https://ersinkoc.github.io/phonebox/pair/#...)
    PBPairLink *link = [PBPairLink pairLinkWithURLString:raw];
    if (!link) {
        self.statusLabel.textColor = self.theme.warnColor;
        self.statusLabel.text = @"Ungültiger Link. Unterstützt: phonebox-usb://..., phonebox://... oder JSON.";
        return;
    }
    [self presentConfirmationForPairLink:link];
}

- (void)onManualUSBPairing {
    [self.linkField resignFirstResponder];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Ohne WLAN (per USB) koppeln"
                                                                   message:@"Gib Name, Token (lan.token) und den 64-stelligen SHA-256 Fingerabdruck (lan-cert.pfx) deines PCs ein."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"PC-Name (z. B. Gaming-PC)";
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Token (aus config.json → lan.token)";
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"SHA-256 Fingerabdruck (64 Hex-Zeichen)";
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Per USB verbinden" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        PBPairingViewController *s = weakSelf;
        UIAlertController *a = weakAlert;
        if (!s || !a) return;
        NSArray *fields = a.textFields;
        NSString *name = fields.count > 0 ? [((UITextField *)fields[0]).text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
        NSString *token = fields.count > 1 ? [((UITextField *)fields[1]).text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
        NSString *fpRaw = fields.count > 2 ? ((UITextField *)fields[2]).text : @"";
        NSString *fp = [PBPairLink cleanFingerprint:fpRaw];

        if (token.length == 0) {
            s.statusLabel.textColor = s.theme.errColor;
            s.statusLabel.text = @"Bitte das Token aus config.json (lan.token) eingeben.";
            return;
        }
        if (![PBPairLink isValidFingerprint:fp]) {
            s.statusLabel.textColor = s.theme.errColor;
            s.statusLabel.text = [NSString stringWithFormat:@"Fingerabdruck ungültig (%lu Zeichen — genau 64 Hex-Zeichen nötig).", (unsigned long)fp.length];
            return;
        }
        if (name.length == 0) name = @"PC (USB)";
        PBPairedComputer *pc = [[PBPairedComputer alloc] initWithName:name hosts:@[] port:8766 token:token fingerprint:fp];
        s.statusLabel.textColor = s.theme.okColor;
        s.statusLabel.text = @"Per USB gespeichert!";
        [s.delegate pairingViewController:s didPairComputer:pc];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentConfirmationForOfflineUSBComputer:(PBPairedComputer *)computer {
    if (!computer) return;
    if (!self.isViewLoaded) {
        self.pendingOfflineComputer = computer;
        return;
    }
    NSString *msg = [NSString stringWithFormat:
        @"Computer: %@\nPrüfcode: %@\n\nVerbindung erfolgt direkt per USB-Kabel (kein WLAN erforderlich).",
        computer.name,
        computer.checkCode];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Ohne WLAN (USB) koppeln?"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Speichern & verbinden" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        PBPairingViewController *s = weakSelf;
        if (!s) return;
        s.statusLabel.textColor = s.theme.okColor;
        s.statusLabel.text = @"Per USB gespeichert!";
        [s.delegate pairingViewController:s didPairComputer:computer];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self onSubmitLink];
    return YES;
}

- (void)presentConfirmationForPairLink:(PBPairLink *)link {
    if (!self.isViewLoaded) {
        self.pendingDeepLink = link;
        return;
    }
    NSString *msg = [NSString stringWithFormat:
        @"Computer: %@\nAdressen: %@:%ld\n\nPrüfcode (muss am PC übereinstimmen):\n%@",
        link.computerName,
        [link.hosts componentsJoinedByString:@", "],
        (long)link.port,
        link.checkCode];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Computer koppeln?"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Koppeln" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self claimLink:link];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)claimLink:(PBPairLink *)link {
    self.statusLabel.text = [NSString stringWithFormat:@"Verbinde mit %@…", link.computerName];
    self.statusLabel.textColor = self.theme.mutedColor;
    [self.spinner startAnimating];
    self.scanButton.enabled = NO;
    self.usbManualButton.enabled = NO;
    self.pairLinkButton.enabled = NO;

    __weak typeof(self) weakSelf = self;
    [PBAgentClient claimPairLink:link completion:^(PBPairedComputer *computer, NSString *errorMessage) {
        PBPairingViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.spinner stopAnimating];
        strongSelf.scanButton.enabled = YES;
        strongSelf.usbManualButton.enabled = YES;
        strongSelf.pairLinkButton.enabled = YES;

        if (computer) {
            strongSelf.statusLabel.text = @"Erfolgreich gekoppelt!";
            strongSelf.statusLabel.textColor = strongSelf.theme.okColor;
            [strongSelf.delegate pairingViewController:strongSelf didPairComputer:computer];
        } else {
            strongSelf.statusLabel.text = errorMessage ?: @"Kopplung fehlgeschlagen.";
            strongSelf.statusLabel.textColor = strongSelf.theme.errColor;
        }
    }];
}

#pragma mark - QR Code Scanner (AVFoundation, iOS 7.0+)

- (void)onStartScanner {
    [self.linkField resignFirstResponder];
    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (status == AVAuthorizationStatusDenied || status == AVAuthorizationStatusRestricted) {
        self.statusLabel.text = @"Kamera-Zugriff verweigert. Bitte unter iPad-Einstellungen → Datenschutz → Kamera erlauben oder Link einfügen.";
        return;
    }
    if (status == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (granted) [self openScannerOverlay];
                else self.statusLabel.text = @"Kamera-Zugriff nicht erteilt.";
            });
        }];
        return;
    }
    [self openScannerOverlay];
}

- (void)openScannerOverlay {
    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!device) {
        self.statusLabel.text = @"Keine Kamera verfügbar. Bitte Pairing-Link einfügen.";
        return;
    }
    NSError *err = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&err];
    if (!input || err) {
        self.statusLabel.text = @"Kamera konnte nicht gestartet werden.";
        return;
    }

    AVCaptureSession *session = [[AVCaptureSession alloc] init];
    if ([session canSetSessionPreset:AVCaptureSessionPreset640x480]) {
        session.sessionPreset = AVCaptureSessionPreset640x480; // Low RAM on iPad mini 1
    }
    if (![session canAddInput:input]) return;
    [session addInput:input];

    AVCaptureMetadataOutput *output = [[AVCaptureMetadataOutput alloc] init];
    if (![session canAddOutput:output]) return;
    [session addOutput:output];
    [output setMetadataObjectsDelegate:self queue:dispatch_get_main_queue()];
    if ([output.availableMetadataObjectTypes containsObject:AVMetadataObjectTypeQRCode]) {
        output.metadataObjectTypes = @[ AVMetadataObjectTypeQRCode ];
    }

    UIView *container = [[UIView alloc] initWithFrame:self.view.bounds];
    container.backgroundColor = [UIColor blackColor];

    AVCaptureVideoPreviewLayer *preview = [AVCaptureVideoPreviewLayer layerWithSession:session];
    preview.videoGravity = AVLayerVideoGravityResizeAspectFill;
    preview.frame = container.bounds;
    [container.layer addSublayer:preview];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [closeBtn setTitle:@"Schließen" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [PBTheme boldFontOfSize:15.0f];
    closeBtn.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.65f];
    closeBtn.layer.cornerRadius = 8.0f;
    [closeBtn addTarget:self action:@selector(stopScanner) forControlEvents:UIControlEventTouchUpInside];
    [container addSubview:closeBtn];

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectZero];
    hint.text = @"Halte den PhoneBox QR-Code vor die Kamera";
    hint.textColor = [UIColor whiteColor];
    hint.textAlignment = NSTextAlignmentCenter;
    hint.font = [PBTheme mediumFontOfSize:15.0f];
    hint.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.55f];
    hint.layer.cornerRadius = 8.0f;
    hint.clipsToBounds = YES;
    [container addSubview:hint];

    [self.view addSubview:container];
    self.scannerContainer = container;
    self.previewLayer = preview;
    self.closeScannerButton = closeBtn;
    self.scannerHintLabel = hint;
    self.captureSession = session;
    self.handlingScan = NO;

    [self viewDidLayoutSubviews];
    [session startRunning];
}

- (void)updateVideoOrientation {
    AVCaptureConnection *conn = self.previewLayer.connection;
    if (!conn || !conn.isVideoOrientationSupported) return;
    UIInterfaceOrientation io = [UIApplication sharedApplication].statusBarOrientation;
    switch (io) {
        case UIInterfaceOrientationLandscapeLeft: conn.videoOrientation = AVCaptureVideoOrientationLandscapeLeft; break;
        case UIInterfaceOrientationLandscapeRight: conn.videoOrientation = AVCaptureVideoOrientationLandscapeRight; break;
        case UIInterfaceOrientationPortraitUpsideDown: conn.videoOrientation = AVCaptureVideoOrientationPortraitUpsideDown; break;
        default: conn.videoOrientation = AVCaptureVideoOrientationPortrait; break;
    }
}

- (void)stopScanner {
    if (self.captureSession) {
        [self.captureSession stopRunning];
        self.captureSession = nil;
    }
    [self.previewLayer removeFromSuperlayer];
    self.previewLayer = nil;
    [self.scannerContainer removeFromSuperview];
    self.scannerContainer = nil;
}

- (void)captureOutput:(AVCaptureOutput *)captureOutput
didOutputMetadataObjects:(NSArray *)metadataObjects
       fromConnection:(AVCaptureConnection *)connection {
    if (self.handlingScan) return;
    for (AVMetadataObject *obj in metadataObjects) {
        if ([obj isKindOfClass:[AVMetadataMachineReadableCodeObject class]]) {
            NSString *val = ((AVMetadataMachineReadableCodeObject *)obj).stringValue;
            PBPairedComputer *usbPC = [PBPairedComputer usbComputerFromImportString:val errorMessage:nil];
            if (usbPC) {
                self.handlingScan = YES;
                [self stopScanner];
                [self presentConfirmationForOfflineUSBComputer:usbPC];
                return;
            }
            PBPairLink *link = [PBPairLink pairLinkWithURLString:val];
            if (link) {
                self.handlingScan = YES;
                [self stopScanner];
                [self presentConfirmationForPairLink:link];
                return;
            }
        }
    }
}

@end
