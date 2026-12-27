import MediaPlayer

/// Library playback on the system music player. Playing there (rather than in
/// an in-app player) is what makes the Lock Screen, headphones, CarPlay and the
/// Music app all agree with Vinyl: iOS owns the audio session and Now Playing.
extension AppleMusicSource {
    func playItems(_ items: [MPMediaItem], startingAt index: Int = 0, shuffle: Bool = false) -> Bool {
        guard let player, !items.isEmpty else { return false }
        player.shuffleMode = shuffle ? .songs : .off
        player.setQueue(with: MPMediaItemCollection(items: items))
        if !shuffle, items.indices.contains(index) {
            player.nowPlayingItem = items[index]
        }
        player.play()
        refreshSoon()
        return true
    }

    /// Apple Music catalog songs by store ID. Subscribers only; no MusicKit
    /// entitlement is needed for this path.
    func playStoreIDs(_ ids: [String]) -> Bool {
        guard let player, !ids.isEmpty else { return false }
        player.shuffleMode = .off
        player.setQueue(with: ids)
        player.play()
        refreshSoon()
        return true
    }

    /// Always the previous song (the transport button restarts the song first).
    func previousTrack() {
        player?.skipToPreviousItem()
        refreshSoon()
    }

    func jump(to item: MPMediaItem) {
        guard let player else { return }
        player.nowPlayingItem = item
        player.play()
        refreshSoon()
    }

    /// Best effort: iOS accepts these calls but gives no feedback on the system queue.
    func queueInsert(_ items: [MPMediaItem], next: Bool) -> Bool {
        guard let player, !items.isEmpty else { return false }
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(itemCollection: MPMediaItemCollection(items: items))
        if next { player.prepend(descriptor) } else { player.append(descriptor) }
        return true
    }

    var shuffleOn: Bool { (player?.shuffleMode ?? .off) != .off }
    var repeatMode: MPMusicRepeatMode { player?.repeatMode ?? .none }
    var queueIndex: Int {
        let i = player?.indexOfNowPlayingItem ?? NSNotFound
        return i == NSNotFound ? -1 : i
    }

    func setShuffle(_ on: Bool) { player?.shuffleMode = on ? .songs : .off }
    func setRepeat(_ mode: MPMusicRepeatMode) { player?.repeatMode = mode }
}
