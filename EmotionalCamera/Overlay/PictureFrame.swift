//
//  PictureFrame.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import Foundation

/// A frame around the whole picture, like a postcard or a painting on a wall.
nonisolated struct PictureFrame: Identifiable, Sendable {
    struct Look: Sendable, Equatable {
        let sprite: String
        /// The opening for the picture, in shares of the frame's width and height.
        let window: CGRect

        /// The smallest 9:16 picture covering the opening.
        var scene: CGRect {
            let side = max(window.width, window.height)
            return CGRect(x: window.midX - side / 2, y: window.midY - side / 2, width: side, height: side)
        }

        /// Gestures and the selection use whole picture widths.
        func picture(_ placement: Placement) -> Placement {
            let origin = SIMD2(Float(scene.minX), Float(scene.minY) * Renderer.height)
            return Placement(center: origin + placement.center * Float(scene.width),
                             width: placement.width * Float(scene.width), rotation: placement.rotation)
        }

        func contains(_ point: SIMD2<Float>) -> Bool {
            window.contains(CGPoint(x: CGFloat(point.x), y: CGFloat(point.y / Renderer.height)))
        }

        func inScene(_ placement: Placement) -> Placement {
            let x = min(max(CGFloat(placement.center.x), window.minX), window.maxX)
            let y = min(max(CGFloat(placement.center.y / Renderer.height), window.minY), window.maxY)
            return Placement(center: [Float((x - scene.minX) / scene.width), Float((y - scene.minY) / scene.height) * Renderer.height],
                             width: placement.width / Float(scene.width), rotation: placement.rotation)
        }
    }

    let id: String
    let title: LocalizedStringResource
    let looks: [Look]

    static let library = [
        PictureFrame(id: "polaroid", title: "Polaroid", looks: [
            Look(sprite: "frame_polaroid_v1", window: CGRect(x: 0.0884, y: 0.0498, width: 0.8213, height: 0.8201)),
            Look(sprite: "frame_polaroid_v2", window: CGRect(x: 0.0904, y: 0.0577, width: 0.8173, height: 0.8145)),
        ]),
        PictureFrame(id: "postcard", title: "Postcard", looks: [
            Look(sprite: "frame_postcard_v1", window: CGRect(x: 0.0884, y: 0.1041, width: 0.8213, height: 0.8201)),
            Look(sprite: "frame_postcard_v2", window: CGRect(x: 0.0884, y: 0.1041, width: 0.8213, height: 0.8201)),
        ]),
        PictureFrame(id: "gallery", title: "Gallery", looks: [
            Look(sprite: "frame_gallery_v1", window: CGRect(x: 0.0763, y: 0.0926, width: 0.8454, height: 0.8137)),
            Look(sprite: "frame_gallery_v2", window: CGRect(x: 0.0763, y: 0.0926, width: 0.8454, height: 0.8137)),
            Look(sprite: "frame_gallery_v3", window: CGRect(x: 0.0863, y: 0.1024, width: 0.8253, height: 0.7941)),
        ]),
        PictureFrame(id: "baroque", title: "Museum", looks: [
            Look(sprite: "frame_baroque_v1", window: CGRect(x: 0.0823, y: 0.0803, width: 0.8333, height: 0.8382)),
            Look(sprite: "frame_baroque_v2", window: CGRect(x: 0.0904, y: 0.0871, width: 0.8173, height: 0.8247)),
            Look(sprite: "frame_baroque_v3", window: CGRect(x: 0.0863, y: 0.0837, width: 0.8253, height: 0.8314)),
        ]),
        PictureFrame(id: "wood", title: "Wood", looks: [
            Look(sprite: "frame_wood_v1", window: CGRect(x: 0.0823, y: 0.0803, width: 0.8333, height: 0.8382)),
            Look(sprite: "frame_wood_v2", window: CGRect(x: 0.0904, y: 0.0871, width: 0.8173, height: 0.8247)),
            Look(sprite: "frame_wood_v3", window: CGRect(x: 0.0843, y: 0.0826, width: 0.8293, height: 0.8337)),
        ]),
        PictureFrame(id: "old_phone", title: "Old Phone", looks: [
            Look(sprite: "frame_old_phone_black", window: CGRect(x: 0.0668, y: 0.1292, width: 0.8621, height: 0.7406)),
            Look(sprite: "frame_old_phone_white", window: CGRect(x: 0.0668, y: 0.1292, width: 0.8642, height: 0.7406)),
        ]),
        PictureFrame(id: "tv_retro", title: "Retro TV", looks: [
            Look(sprite: "frame_tv_retro_v1", window: CGRect(x: 0.1130, y: 0.0927, width: 0.7722, height: 0.7698)),
            Look(sprite: "frame_tv_retro_v2", window: CGRect(x: 0.1185, y: 0.1219, width: 0.7611, height: 0.7635)),
            Look(sprite: "frame_tv_retro_v3", window: CGRect(x: 0.1185, y: 0.1115, width: 0.7611, height: 0.7604)),
        ]),
        PictureFrame(id: "film", title: "Film Strip", looks: [
            Look(sprite: "frame_film_v1", window: CGRect(x: 0.0964, y: 0.0984, width: 0.8052, height: 0.8054)),
        ]),
        PictureFrame(id: "scrapbook", title: "Scrapbook", looks: [
            Look(sprite: "frame_scrapbook_v1", window: CGRect(x: 0.0964, y: 0.0984, width: 0.8052, height: 0.8054)),
            Look(sprite: "frame_scrapbook_v2", window: CGRect(x: 0.0964, y: 0.0984, width: 0.8052, height: 0.8054)),
            Look(sprite: "frame_scrapbook_v3", window: CGRect(x: 0.0964, y: 0.0984, width: 0.7972, height: 0.8043)),
        ]),
        PictureFrame(id: "lace", title: "Lace", looks: [
            Look(sprite: "frame_lace_v1", window: CGRect(x: 0.0857, y: 0.0799, width: 0.8265, height: 0.8219)),
            Look(sprite: "frame_lace_v2", window: CGRect(x: 0.0857, y: 0.0799, width: 0.8265, height: 0.8219)),
            Look(sprite: "frame_lace_v3", window: CGRect(x: 0.0857, y: 0.0799, width: 0.8265, height: 0.8219)),
        ]),
        PictureFrame(id: "envelope", title: "Envelope", looks: [
            Look(sprite: "frame_envelope_v1", window: CGRect(x: 0.0788, y: 0.0789, width: 0.8402, height: 0.8238)),
            Look(sprite: "frame_envelope_v2", window: CGRect(x: 0.0806, y: 0.0811, width: 0.8368, height: 0.8219)),
            Look(sprite: "frame_envelope_v3", window: CGRect(x: 0.0840, y: 0.0810, width: 0.8299, height: 0.8210)),
        ]),
        PictureFrame(id: "window_snow", title: "Winter Window", looks: [
            Look(sprite: "frame_window_snow_v1", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
            Look(sprite: "frame_window_snow_v2", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
            Look(sprite: "frame_window_snow_v3", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
        ]),
        PictureFrame(id: "christmas", title: "Christmas", looks: [
            Look(sprite: "frame_christmas_v1", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
            Look(sprite: "frame_christmas_v2", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
            Look(sprite: "frame_christmas_v3", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
        ]),
        PictureFrame(id: "new_year", title: "New Year", looks: [
            Look(sprite: "frame_new_year_v1", window: CGRect(x: 0.0827, y: 0.0950, width: 0.8327, height: 0.8090)),
            Look(sprite: "frame_new_year_v2", window: CGRect(x: 0.0900, y: 0.1076, width: 0.8180, height: 0.7924)),
            Look(sprite: "frame_new_year_v3", window: CGRect(x: 0.0907, y: 0.1048, width: 0.8165, height: 0.7915)),
        ]),
        PictureFrame(id: "lunar_new_year", title: "Lunar New Year", looks: [
            Look(sprite: "frame_lunar_new_year_v1", window: CGRect(x: 0.0847, y: 0.1037, width: 0.8286, height: 0.8002)),
            Look(sprite: "frame_lunar_new_year_v2", window: CGRect(x: 0.0900, y: 0.1130, width: 0.8180, height: 0.7902)),
            Look(sprite: "frame_lunar_new_year_v3", window: CGRect(x: 0.0887, y: 0.1026, width: 0.8206, height: 0.7937)),
        ]),
        PictureFrame(id: "valentines", title: "Valentine’s Day", looks: [
            Look(sprite: "frame_valentines_v1", window: CGRect(x: 0.0823, y: 0.0826, width: 0.8333, height: 0.8337)),
            Look(sprite: "frame_valentines_v2", window: CGRect(x: 0.0823, y: 0.0826, width: 0.8333, height: 0.8337)),
            Look(sprite: "frame_valentines_v3", window: CGRect(x: 0.0823, y: 0.0826, width: 0.8333, height: 0.8337)),
        ]),
        PictureFrame(id: "march_8", title: "8 March", looks: [
            Look(sprite: "frame_march_8_v1", window: CGRect(x: 0.0823, y: 0.0826, width: 0.8333, height: 0.8337)),
            Look(sprite: "frame_march_8_v2", window: CGRect(x: 0.0823, y: 0.0826, width: 0.8333, height: 0.8337)),
            Look(sprite: "frame_march_8_v3", window: CGRect(x: 0.0823, y: 0.0826, width: 0.8333, height: 0.8337)),
        ]),
        PictureFrame(id: "easter", title: "Easter", looks: [
            Look(sprite: "frame_easter_v1", window: CGRect(x: 0.0907, y: 0.0837, width: 0.8165, height: 0.8111)),
            Look(sprite: "frame_easter_v2", window: CGRect(x: 0.0827, y: 0.0735, width: 0.8327, height: 0.8269)),
            Look(sprite: "frame_easter_v3", window: CGRect(x: 0.0948, y: 0.0871, width: 0.8085, height: 0.8054)),
        ]),
        PictureFrame(id: "autumn", title: "Autumn", looks: [
            Look(sprite: "frame_autumn_v1", window: CGRect(x: 0.0944, y: 0.0969, width: 0.8093, height: 0.8052)),
            Look(sprite: "frame_autumn_v2", window: CGRect(x: 0.0981, y: 0.0990, width: 0.8019, height: 0.8010)),
            Look(sprite: "frame_autumn_v3", window: CGRect(x: 0.0981, y: 0.0969, width: 0.8019, height: 0.8052)),
        ]),
        PictureFrame(id: "halloween", title: "Halloween", looks: [
            Look(sprite: "frame_halloween_v1", window: CGRect(x: 0.0907, y: 0.0837, width: 0.8165, height: 0.8111)),
            Look(sprite: "frame_halloween_v2", window: CGRect(x: 0.0827, y: 0.0735, width: 0.8327, height: 0.8235)),
            Look(sprite: "frame_halloween_v3", window: CGRect(x: 0.0948, y: 0.0871, width: 0.8085, height: 0.8054)),
        ]),
        PictureFrame(id: "birthday", title: "Birthday", looks: [
            Look(sprite: "frame_birthday_v1", window: CGRect(x: 0.0981, y: 0.0990, width: 0.8019, height: 0.8010)),
            Look(sprite: "frame_birthday_v2", window: CGRect(x: 0.1000, y: 0.1010, width: 0.7981, height: 0.7979)),
            Look(sprite: "frame_birthday_v3", window: CGRect(x: 0.0981, y: 0.0990, width: 0.8019, height: 0.8031)),
        ]),
        PictureFrame(id: "wedding", title: "Wedding", looks: [
            Look(sprite: "frame_wedding_v1", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
            Look(sprite: "frame_wedding_v2", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
            Look(sprite: "frame_wedding_v3", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8156)),
        ]),
        PictureFrame(id: "baby", title: "New Baby", looks: [
            Look(sprite: "frame_baby_v1", window: CGRect(x: 0.0924, y: 0.0916, width: 0.8133, height: 0.8100)),
            Look(sprite: "frame_baby_v2", window: CGRect(x: 0.0924, y: 0.0803, width: 0.8133, height: 0.8156)),
            Look(sprite: "frame_baby_v3", window: CGRect(x: 0.0924, y: 0.0803, width: 0.8133, height: 0.8088)),
        ]),
        PictureFrame(id: "graduation", title: "Graduation", looks: [
            Look(sprite: "frame_graduation_v1", window: CGRect(x: 0.0847, y: 0.0905, width: 0.8286, height: 0.8247)),
            Look(sprite: "frame_graduation_v2", window: CGRect(x: 0.0863, y: 0.0905, width: 0.8253, height: 0.8247)),
            Look(sprite: "frame_graduation_v3", window: CGRect(x: 0.0847, y: 0.0905, width: 0.8286, height: 0.8247)),
        ]),
        PictureFrame(id: "summer", title: "Summer", looks: [
            Look(sprite: "frame_summer_v1", window: CGRect(x: 0.0847, y: 0.0905, width: 0.8286, height: 0.8247)),
            Look(sprite: "frame_summer_v2", window: CGRect(x: 0.0847, y: 0.0905, width: 0.8286, height: 0.8247)),
            Look(sprite: "frame_summer_v3", window: CGRect(x: 0.0847, y: 0.0904, width: 0.8286, height: 0.8237)),
        ]),
        PictureFrame(id: "pets", title: "Pets", looks: [
            Look(sprite: "frame_pets_v1", window: CGRect(x: 0.1185, y: 0.1167, width: 0.7611, height: 0.7604)),
            Look(sprite: "frame_pets_v2", window: CGRect(x: 0.1185, y: 0.1219, width: 0.7611, height: 0.7583)),
            Look(sprite: "frame_pets_v3", window: CGRect(x: 0.1185, y: 0.1167, width: 0.7611, height: 0.7604)),
        ]),
    ]
}
