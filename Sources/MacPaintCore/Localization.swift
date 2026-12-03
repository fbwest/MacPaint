import Foundation

public enum AppLanguage:String,CaseIterable {
    case english="en",russian="ru"
    public var nativeName:String { self == .english ? "English" : "Русский" }

    public static func preferred(in identifiers:[String])->AppLanguage {
        for identifier in identifiers {
            let code=identifier.replacingOccurrences(of:"_",with:"-").split(separator:"-").first.map(String.init)?.lowercased()
            if let code,let language=AppLanguage(rawValue:code) {return language}
        }
        return .english
    }
}

/// A separate preference leaves macOS language settings untouched and permits live UI updates.
public final class Localization {
    public static var shared=Localization()
    public static let didChange=Notification.Name("MacPaintLanguageDidChange")
    public static let preferenceKey="MacPaintInterfaceLanguage"
    private let defaults:UserDefaults
    private let preferredLanguages:()->[String]
    private var bundles:[AppLanguage:Bundle]=[:]

    public init(defaults:UserDefaults = .standard,preferredLanguages:@escaping()->[String] = {Locale.preferredLanguages}) {
        self.defaults=defaults;self.preferredLanguages=preferredLanguages
    }
    public var selection:AppLanguage? {defaults.string(forKey:Self.preferenceKey).flatMap(AppLanguage.init(rawValue:))}
    public var language:AppLanguage {selection ?? AppLanguage.preferred(in:preferredLanguages())}

    public func select(_ selection:AppLanguage?) {
        guard selection != self.selection else{return}
        if let selection {defaults.set(selection.rawValue,forKey:Self.preferenceKey)}
        else {defaults.removeObject(forKey:Self.preferenceKey)}
        NotificationCenter.default.post(name:Self.didChange,object:self)
    }
    public func text(_ key:String)->String {bundle(for:language).localizedString(forKey:key,value:key,table:nil)}
    public func catalog(for language:AppLanguage)->[String:String] {
        guard let url=bundle(for:language).url(forResource:"Localizable",withExtension:"strings"),
              let data=try? Data(contentsOf:url),
              let catalog=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:String] else{return [:]}
        return catalog
    }
    private func bundle(for language:AppLanguage)->Bundle {
        if let bundle=bundles[language] {return bundle}
        let resources=Bundle.main.url(forResource:"MacPaint_MacPaintCore",withExtension:"bundle").flatMap(Bundle.init(url:)) ?? Bundle.module
        let bundle=resources.path(forResource:language.rawValue,ofType:"lproj").flatMap(Bundle.init(path:)) ?? resources
        bundles[language]=bundle;return bundle
    }
}

public func L(_ key:String,_ arguments:CVarArg...)->String {
    let text=Localization.shared.text(key)
    return arguments.isEmpty ? text : String(format:text,locale:Locale(identifier:Localization.shared.language.rawValue),arguments:arguments)
}
