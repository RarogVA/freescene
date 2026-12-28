package local.freescene.freescene

import android.graphics.Color
import android.graphics.drawable.AdaptiveIconDrawable
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.ColorDrawable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class LauncherIconTest {
    @Test fun mergedManifestResolvesTheLauncherArtworkForEachFlavor() {
        val app = RuntimeEnvironment.getApplication()
        val info = app.applicationInfo
        val icon = app.getDrawable(info.icon)
        if (BuildConfig.FLAVOR == "tv") {
            assertEquals(R.drawable.brand_icon, info.icon)
            assertTrue(icon is BitmapDrawable)
            assertTrue(app.getDrawable(R.mipmap.ic_launcher) is BitmapDrawable)
            assertEquals("tv_brand_banner", app.resources.getResourceEntryName(info.banner))
        } else {
            assertEquals(R.mipmap.ic_launcher, info.icon)
            assertTrue(icon is AdaptiveIconDrawable)
            val adaptive = icon as AdaptiveIconDrawable
            val brand = app.getDrawable(R.drawable.brand_icon) as BitmapDrawable
            assertTrue((adaptive.foreground as BitmapDrawable).bitmap.sameAs(brand.bitmap))
            assertEquals(Color.parseColor("#1B1B26"), (adaptive.background as ColorDrawable).color)
        }
    }
}
