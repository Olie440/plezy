package com.edde746.plezy

import org.junit.Assert.assertEquals
import org.junit.Test

class FlutterRendererPolicyTest {

  @Test
  fun affected32BitTclTvUsesSkia() {
    val renderer = select(manufacturer = "TCL", is64Bit = false)

    assertEquals(FlutterRenderer.SKIA, renderer)
    assertEquals("--enable-impeller=false", renderer.shellArgument)
    assertEquals("Skia", renderer.diagnosticName)
  }

  @Test
  fun capable64BitTclTvKeepsAutomaticImpellerBackend() {
    assertEquals(FlutterRenderer.IMPELLER, select(manufacturer = "TCL", is64Bit = true))
  }

  @Test
  fun ordinary32BitAndroidTvUsesSkia() {
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "SEI Robotics", is64Bit = false))
  }

  @Test
  fun unsupportedTvsStayOnSkia() {
    assertEquals(FlutterRenderer.SKIA, select(sdkInt = 30))
    assertEquals(FlutterRenderer.SKIA, select(supportsVulkan11 = false))
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "Amazon"))
  }

  @Test
  fun existingDeviceDenylistStillTakesPrecedence() {
    assertEquals(FlutterRenderer.SKIA, select(isEWaste = true, isAndroidTv = false))
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "NVIDIA", isAndroidTv = false))
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "Huawei", isAndroidTv = false))
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "HONOR", isAndroidTv = false))
  }

  @Test
  fun shieldTvUsesImpeller() {
    // Shield TV Pro (2019): Android 11, 64-bit Tegra X1+ with Vulkan 1.1.
    assertEquals(FlutterRenderer.IMPELLER, select(manufacturer = "NVIDIA", sdkInt = 30))
  }

  @Test
  fun shieldTvWithoutImpellerRequirementsStaysOnSkia() {
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "NVIDIA", sdkInt = 30, supportsVulkan11 = false))
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "NVIDIA", sdkInt = 30, is64Bit = false))
    assertEquals(FlutterRenderer.SKIA, select(isEWaste = true, manufacturer = "NVIDIA", sdkInt = 30))
  }

  @Test
  fun compatibilityBuildKeepsEveryNvidiaDeviceOnSkia() {
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "NVIDIA", sdkInt = 30, shieldImpeller = false))
    assertEquals(FlutterRenderer.SKIA, select(manufacturer = "NVIDIA", sdkInt = 34, shieldImpeller = false))
  }

  @Test
  fun compatibilitySwitchLeavesOtherDevicesAlone() {
    assertEquals(FlutterRenderer.IMPELLER, select(manufacturer = "TCL", shieldImpeller = false))
    assertEquals(FlutterRenderer.SKIA, select(sdkInt = 30, shieldImpeller = false))
  }

  @Test
  fun ordinaryAndroidDevicesKeepAutomaticImpellerBackend() {
    assertEquals(
      FlutterRenderer.IMPELLER,
      select(manufacturer = "Samsung", isAndroidTv = false, sdkInt = 28, is64Bit = false)
    )
  }

  @Test
  fun nonTvDevicesWithoutVulkan11UseSkia() {
    // Nexus 7 (2013) on LineageOS 21: modern API level, Adreno 320 without Vulkan (#2948).
    assertEquals(
      FlutterRenderer.SKIA,
      select(manufacturer = "asus", isAndroidTv = false, sdkInt = 34, supportsVulkan11 = false, is64Bit = false)
    )
  }

  private fun select(
    isEWaste: Boolean = false,
    manufacturer: String = "Google",
    isAndroidTv: Boolean = true,
    sdkInt: Int = 31,
    supportsVulkan11: Boolean = true,
    is64Bit: Boolean = true,
    shieldImpeller: Boolean = true
  ): FlutterRenderer = FlutterRendererPolicy.select(
    isEWaste = isEWaste,
    manufacturer = manufacturer,
    isAndroidTv = isAndroidTv,
    sdkInt = sdkInt,
    supportsVulkan11 = supportsVulkan11,
    is64Bit = is64Bit,
    shieldImpeller = shieldImpeller
  )
}
