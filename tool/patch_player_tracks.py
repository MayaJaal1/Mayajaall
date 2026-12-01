"""Expose real ExoPlayer audio tracks in pinned better_player 0.0.84."""
from pathlib import Path
import sys
import re
root = Path(sys.argv[1]) / 'android/src/main/kotlin/com/jhomlala/better_player'
plugin = root / 'BetterPlayerPlugin.kt'
player = root / 'BetterPlayer.kt'
gradle = Path(sys.argv[1]) / 'android/build.gradle'
configuration = gradle.read_text()
configuration, count = re.subn(r'ext\.exoPlayerVersion\s*=\s*"[^\"]+"', 'ext.exoPlayerVersion = "2.19.1"', configuration)
if count != 1:
    raise SystemExit('Pinned BetterPlayer ExoPlayer version anchor changed')
gradle.write_text(configuration)
data_utils = root / 'DataSourceUtils.kt'
utils = data_utils.read_text()
if 'MayaCinemaTransport' not in utils:
    anchor = '        val dataSourceFactory: DataSource.Factory = DefaultHttpDataSource.Factory()'
    if utils.count(anchor) != 1:
        raise SystemExit('Pinned BetterPlayer HTTP factory anchor changed')
    bridge = '''        val mediaContext = headers?.get("X-Maya-Media-Context")
        if (!mediaContext.isNullOrEmpty()) {
            val factory = Class.forName("com.mayajaal.online.MayaCinemaTransport")
                .getMethod("dataSource", String::class.java, String::class.java, Map::class.java)
                .invoke(null, mediaContext, userAgent, headers)
            return factory as DataSource.Factory
        }
'''
    data_utils.write_text(utils.replace(anchor, bridge + anchor, 1))
source = player.read_text()
source = source.replace('import com.google.android.exoplayer2.trackselection.TrackSelectionOverrides',
                        'import com.google.android.exoplayer2.trackselection.TrackSelectionOverride')
# New ExoPlayer factories require a non-null provider; retain their default
# provider whenever this source has no DRM configuration.
source = source.replace('.setDrmSessionManagerProvider(drmSessionManagerProvider)',
                        '.apply { drmSessionManagerProvider?.let { setDrmSessionManagerProvider(it) } }')
anchor = '    private fun setAudioTrack(rendererIndex: Int, groupIndex: Int, groupElementIndex: Int) {'
start = source.find(anchor)
if start < 0:
    raise SystemExit('Pinned BetterPlayer native audio selection anchor changed')
opening = source.index('{', start)
depth, end = 1, opening + 1
while depth:
    depth += (source[end] == '{') - (source[end] == '}')
    end += 1
source = source[:start] + '    private fun setAudioTrack(rendererIndex: Int, groupIndex: Int, groupElementIndex: Int) {\n        val mapped = trackSelector.currentMappedTrackInfo ?: return\n        trackSelector.setParameters(trackSelector.parameters.buildUpon()\n            .setRendererDisabled(rendererIndex, false)\n            .setOverrideForType(TrackSelectionOverride(mapped.getTrackGroups(rendererIndex)[groupIndex], groupElementIndex)))\n    }' + source[end:]
player.write_text(source)
if 'fun mayaAudioTracks()' not in source:
    anchor = '    fun setAudioTrack(name: String, index: Int) {'
    if source.count(anchor) != 1:
        raise SystemExit('Pinned BetterPlayer audio anchor changed')
    methods = '''    fun mayaAudioTracks(): List<Map<String, Any?>> {
        val mapped = trackSelector.currentMappedTrackInfo ?: return emptyList()
        val output = mutableListOf<Map<String, Any?>>()
        val selected = exoPlayer?.audioFormat
        for (renderer in 0 until mapped.rendererCount) {
            if (mapped.getRendererType(renderer) != com.google.android.exoplayer2.C.TRACK_TYPE_AUDIO) continue
            val groups = mapped.getTrackGroups(renderer)
            for (group in 0 until groups.length) {
                for (track in 0 until groups[group].length) {
                    val format = groups[group].getFormat(track)
                    output.add(mapOf("renderer" to renderer, "group" to group, "track" to track,
                        "language" to (format.language ?: "und"),
                        "label" to (format.label ?: format.language ?: "Audio ${output.size + 1}"),
                        "selected" to (selected != null && selected.id == format.id && selected.language == format.language)))
                }
            }
        }
        return output
    }

    fun mayaSelectAudioTrack(renderer: Int, group: Int, track: Int): Boolean {
        val mapped = trackSelector.currentMappedTrackInfo ?: return false
        if (renderer < 0 || renderer >= mapped.rendererCount || mapped.getRendererType(renderer) != com.google.android.exoplayer2.C.TRACK_TYPE_AUDIO) return false
        val groups = mapped.getTrackGroups(renderer)
        if (group < 0 || group >= groups.length || track < 0 || track >= groups[group].length) return false
        trackSelector.setParameters(trackSelector.parameters.buildUpon()
            .setRendererDisabled(renderer, false)
            .setOverrideForType(TrackSelectionOverride(groups[group], track)))
        return true
    }

'''
    player.write_text(source.replace(anchor, methods + anchor, 1))
source = plugin.read_text()
if '"mayaGetAudioTracks" ->' not in source:
    anchor = '            SET_AUDIO_TRACK_METHOD -> {'
    if source.count(anchor) != 1:
        raise SystemExit('Pinned BetterPlayer method channel anchor changed')
    dispatch = '''            "mayaGetAudioTracks" -> result.success(player.mayaAudioTracks())
            "mayaSelectAudioTrack" -> {
                val renderer = call.argument<Int>("renderer") ?: -1
                val group = call.argument<Int>("group") ?: -1
                val track = call.argument<Int>("track") ?: -1
                result.success(player.mayaSelectAudioTrack(renderer, group, track))
            }
'''
    plugin.write_text(source.replace(anchor, dispatch + anchor, 1))
print('Native audio track enumeration and selection enabled.')
