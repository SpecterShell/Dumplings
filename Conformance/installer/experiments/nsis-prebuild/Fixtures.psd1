@{
  Fixtures = @(
    @{
      Key = 'bongocat'; Path = 'Installers/NSIS/ayangweb.BongoCat/1.1.0/BongoCat_1.1.0_x64-setup.exe'
      Sha256  = 'C83F2963CB38056273AA98731704C8DA650A4BB5BEBE4262B4887BA2DB76A935'
      Options = @{ Architecture = 'x64' }
    }
    @{
      Key = 'dbeaver-open'; Path = 'Installers/NSIS/DBeaver.DBeaver.Community/26.1.3/dbeaver-ce-26.1.3-windows-x86_64.exe'
      Sha256  = 'DF3E522E3DBD4E6A7F91DCD8E422A0BE13220D2E895A681B5B6732ADB518297D'
      Options = @{ Architecture = 'x64' }
    }
    @{
      Key = 'tencent-fresh'; Path = 'Installers/NSIS/Tencent.TencentMeeting/3.44.10.457/TencentMeeting_0300000000_3.44.10.457_x86_64.publish.exe'
      Sha256  = '91C02F0877B83052B4D2C0C20736ED1CA6DBC64F5FB09DA3911A5DE91A51BD93'
      Options = @{ Architecture = 'x64'; FileSystem = @{}; FileSystemComplete = $true }
    }
  )
}
