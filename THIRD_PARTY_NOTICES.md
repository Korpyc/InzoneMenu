# InzoneMenu credits and third-party notices

InzoneMenu is an independent project. Sony Corporation does not sponsor, endorse or maintain it. Sony and INZONE are trademarks of their respective owners. These names identify compatible hardware. The MIT license for InzoneMenu grants no rights to third-party trademarks.

## Interoperability references

InzoneMenu implements its own receiver communication in C and Swift. The following projects helped us interpret the receiver’s messages. Their licenses apply to their own materials.

- [inzone-h9-mac](https://github.com/jpcarranza94/inzone-h9-mac/blob/9c9b66696c08fd3320493132cada7bff7533d84d/docs/protocol.md) by Juan Carranza (MIT). First-generation H9/H7 serial packet format.
- [inzone-linux](https://github.com/TomoriLab/inzone-linux/blob/0ab38fac22a7b58aa04622ed4654edc6bffeb180/Sources/InzoneCore/Device.swift) by Euiseo Cha (MIT). Device setting fields and value ranges.
- [OpenInzone](https://github.com/stepan-anton/openinzone/tree/3839033584bb88acd4d92cd9c423828db64640b7) by penguinwokrs and contributors ([GPL-3.0-only](https://github.com/stepan-anton/openinzone/blob/3839033584bb88acd4d92cd9c423828db64640b7/LICENSE)). Protocol notes and setting catalogue consulted for message IDs and field meanings. InzoneMenu does not include or link OpenInzone code.

## Release tooling

The release process uses [Sparkle’s sign_update tool](https://sparkle-project.org/documentation/publishing/) to sign disk images. Neither the tool nor the Sparkle framework ships with InzoneMenu.

## MIT notices for the reference projects

### inzone-h9-mac

MIT License

Copyright (c) 2026 Juan Carranza

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

### inzone-linux

MIT License

Copyright (c) 2026 Euiseo Cha <escha@zeroday0619.dev>

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
