# Page finder

ClearScan's own model, trained for this app. It sees a 256 x 320 thumbnail and marks which parts are
the page and where its corners are; `PageGeometry.kt` turns that into exact corners.
`tool/page_finder/` has the training code and method.

It contains no pictures. It learned from ambientCG textures (CC0), Open Images photos (CC BY 4.0
annotations, CC BY 2.0 images), SmartDoc 2015 (CC BY 4.0; Burie et al., "ICDAR 2015 Competition on
Smartphone Document Capture and OCR"), and started from MobileNetV3 weights by timm (Apache 2.0).
